import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
// three groups, all uploaded and placed in the Vier Reiche draft, none published: the first seven (draft v137), the next five (v141) and the last twenty (v161, uploaded 2026-12-28: eight interior props, four village props, market table, rope, wall lantern, banner, pennant, bunting, stall cover and stall sides)
const placedNames = ['bed', 'table', 'chair', 'fireplace', 'barrel', 'market-stall', 'well'];
const laterNames = ['handcart', 'street-lantern', 'crate-stack', 'goods-crate', 'grain-sack'];
const lastNames = ['shelf', 'bookcase', 'barrel-rack', 'bench', 'oven', 'workbench', 'tool-set', 'bucket', 'signpost', 'shop-sign', 'notice-board', 'hay-bales', 'market-table', 'rope', 'wall-lantern', 'banner', 'pennant', 'bunting', 'stall-cover', 'stall-sides'];
const names = [...placedNames, ...laterNames, ...lastNames];
const GLOW_LAST = {oven: ['fire-glow'], 'wall-lantern': ['lantern-glow']};   // glow meshes of the last twenty props (each a separate mesh)
// pivot statement per prop (PIVOTS in crown_props_defs.py); every prop not listed stands on the floor
const WALL_PIVOT = /back face against the wall .*glTF min z = 0.*z = 0 is the lowest point/;
const WALL_PROPS = ['wall-lantern', 'banner'];
const POLE_PIVOT = /foot of the pole on the floor .*z = 0 is the lowest point/;
const HANG_PIVOT = /middle of the line between the two end hooks .*lowest point is below 0 on purpose/;
const STALL_PIVOT = /same as env-crown-prop-market-stall: x = y = 0 .*z = 0 is the stall floor; the cloth floats above z = 0 on purpose .*while the separate mesh posts reach z = 0/;
const PIVOT = {'wall-lantern': WALL_PIVOT, banner: WALL_PIVOT, pennant: POLE_PIVOT, bunting: HANG_PIVOT, 'stall-cover': STALL_PIVOT};
const pivotOf = n => PIVOT[n] ?? /middle of the footprint on the floor/;
const isLast = id => lastNames.some(n => id === `env-crown-prop-${n}`);
const isFirst = id => placedNames.some(n => id === `env-crown-prop-${n}`);
const ids = names.map(n => `env-crown-prop-${n}`);
// target sizes in studs (w x d x h): the original brief, adjusted to the design sheet on 2026-12-27 (table, chair, barrel, fireplace 8.4 x 4 x 7.2, market stall height 7.8, well); the built bounding box must stay within 8 percent of each side
const target = {bed: [4.6, 8, 3], table: [6, 4, 2.8], chair: [2.4, 2.4, 4.1], fireplace: [8.4, 4, 7.2], barrel: [2.8, 2.8, 3.1], 'market-stall': [10, 6, 7.8], well: [8, 8, 8.7],
  handcart: [8, 4, 3.9], 'street-lantern': [2.1, 2.1, 10], 'crate-stack': [5.2, 4.2, 5], 'goods-crate': [3, 3, 2.8], 'grain-sack': [2.6, 2.2, 2.2],
  shelf: [3.4, 1.5, 3.8], bookcase: [3.8, 1.6, 4.6], 'barrel-rack': [5.4, 2.8, 5.2], bench: [6.4, 1.9, 2.1], oven: [7, 5, 6.4], workbench: [7, 3.9, 4.85], 'tool-set': [3.2, 0.4, 5.8], bucket: [2.4, 2.4, 2.45],
  signpost: [3.9, 0.87, 6.4], 'shop-sign': [5, 0.8, 5.3], 'notice-board': [6.3, 0.9, 5], 'hay-bales': [5.7, 3.6, 3.4],
  'market-table': [6, 3.7, 2.55], rope: [2.9, 2.9, 1.2], 'wall-lantern': [1.55, 3.8, 4.4], banner: [5.5, 0.9, 6.5],
  pennant: [6.45, 0.98, 6.98], bunting: [11.4, 0.38, 4.8], 'stall-cover': [10, 5.92, 7.77], 'stall-sides': [7, 5.06, 5.29]};
// expected front statement of the later group (each prop names its own front)
const FRONT = {handcart: /long side with a wheel; the drawbar .* -X/, 'street-lantern': /all four sides are identical/, 'crate-stack': /small crate standing in front at the right/, 'goods-crate': /no functional front/, 'grain-sack': /no functional front/,
  shelf: /open shelf side .* closed back faces \+Y/, bookcase: /open side with the books/, 'barrel-rack': /open side with the barrel ends/, bench: /long seat side/, oven: /arched oven opening/, workbench: /anvil stands at the left/, 'tool-set': /D-grip spade at -X/, bucket: /no functional front/,
  signpost: /arrow pointing to \+X/, 'shop-sign': /relief beer mug/, 'notice-board': /board side with the notes/, 'hay-bales': /two-layer stack/,
  'market-table': /pointed cloth end/, rope: /no functional front/, 'wall-lantern': /arm with the hanging lantern points away from the wall/, banner: /golden lion head/,
  pennant: /pennant tip points to \+X/, bunting: /blue, yellow, blue, yellow, blue/, 'stall-cover': /scalloped edge .* posts/, 'stall-sides': /cloth hangs longer on the front side/};
const MODEL_IDS = {'env-crown-prop-bed': '92474509391989', 'env-crown-prop-table': '137188061709943', 'env-crown-prop-chair': '70954399715413', 'env-crown-prop-fireplace': '117113786569609', 'env-crown-prop-barrel': '97523117695885', 'env-crown-prop-market-stall': '73308315382660', 'env-crown-prop-well': '120875780891149',
  'env-crown-prop-handcart': '91278565464695', 'env-crown-prop-street-lantern': '114990229756773', 'env-crown-prop-crate-stack': '101009175764765', 'env-crown-prop-goods-crate': '115955219263191', 'env-crown-prop-grain-sack': '70392320597886',
  'env-crown-prop-shelf': '91637303201644', 'env-crown-prop-bookcase': '93203728274180', 'env-crown-prop-barrel-rack': '128970423981262', 'env-crown-prop-bench': '140408527497165', 'env-crown-prop-oven': '120299067839936',
  'env-crown-prop-workbench': '127058968216312', 'env-crown-prop-tool-set': '81902581686095', 'env-crown-prop-bucket': '125709106580775', 'env-crown-prop-signpost': '93009385832670', 'env-crown-prop-shop-sign': '97631960628216',
  'env-crown-prop-notice-board': '101742378230898', 'env-crown-prop-hay-bales': '108794627691496', 'env-crown-prop-market-table': '91302648990062', 'env-crown-prop-rope': '104323577613906', 'env-crown-prop-wall-lantern': '125392120468955',
  'env-crown-prop-banner': '130353706558051', 'env-crown-prop-pennant': '83181466708703', 'env-crown-prop-bunting': '115626928955955', 'env-crown-prop-stall-cover': '83831715204342', 'env-crown-prop-stall-sides': '97733162388231'};
const DRAFT = id => isFirst(id) ? 'v137' : isLast(id) ? 'v161' : 'v141';
const UPLOADED = id => isLast(id) ? '2026-12-28' : '2026-12-27';
// placement of the last twenty in draft v161: model number, house-local x, z (door side +Z), yaw, collision statement (CollisionKind: none = no collision, posts = two front posts only)
const PLACED = {shelf: [79, -10, -15.2, 180, 'box'], bookcase: [80, -5, -15.1, 180, 'box'], 'barrel-rack': [81, 13.5, -10, 90, 'box'], bench: [82, 13.9, -2.5, 90, 'box'], oven: [83, -36.4, 12.5, 270, 'box'],
  workbench: [84, -22, 0, 180, 'box'], 'tool-set': [85, -28.5, -1.8, 180, 'none'], bucket: [86, -2.5, -13, 180, 'box'], signpost: [87, -1, 36, 180, 'post'], 'shop-sign': [88, -15.5, 37, 0, 'thin'],
  'notice-board': [89, 20, 40, 0, 'thin'], 'hay-bales': [90, 21, 15, 180, 'box'], 'market-table': [91, -43, 7, 90, 'box'], rope: [92, 8.5, 28, 180, 'box'], 'wall-lantern': [93, 17.9, -8, 270, 'none'],
  banner: [94, -13, 18.15, 180, 'none'], pennant: [95, 21, 22, 180, 'post'], bunting: [96, -28, 19.2, 180, 'none'], 'stall-cover': [97, -43, 7, 90, 'posts'], 'stall-sides': [98, -43, 30, 180, 'box']};
const nameOf = id => id.replace('env-crown-prop-', '');
const PLACEMENT_KEYS = ['ground', 'maxSlopeDeg', 'clearanceStuds', 'goesWith', 'avoidWith', 'density'];
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));

function readGlb(file) {
  const b = fs.readFileSync(file);
  const jl = b.readUInt32LE(12);
  return JSON.parse(b.toString('utf8', 20, 20 + jl));
}

for (const [i, id] of ids.entries()) {
  test(`${id}: spec states size, pivot, front, collision and budget`, () => {
    const s = read(`assets/specs/${id}.json`);
    assert.equal(s.id, id);
    const t = target[names[i]];
    assert.equal(s.dimensions.length, 3);
    s.dimensions.forEach((d, k) => assert.ok(Math.abs(d - t[k]) <= 0.08 * t[k], `${id}: dimension ${k} is ${d}, target ${t[k]}`));
    assert.match(s.pivot, pivotOf(names[i]), `${id}: pivot not stated`);
    assert.match(s.front, /-Y/, `${id}: front not stated`);
    assert.ok(s.collision && typeof s.collision.note === 'string' && s.collision.note.length > 20, `${id}: collision note missing`);
    assert.ok(Array.isArray(s.collision.proxies) && s.collision.proxies.length >= 1, `${id}: no collision proxies`);
    for (const p of s.collision.proxies) assert.ok(['Box', 'Hull'].includes(p.fidelity), `${id}: proxy ${p.name} is ${p.fidelity}`);
    assert.ok(s.modules.length >= 1);
    for (const m of s.modules) assert.ok(m.triangles <= 3000, `${id}: module ${m.name} has ${m.triangles} triangles`);
    assert.ok(s.modules.length <= 4, `${id}: ${s.modules.length} meshes (max 4)`);
    const total = s.modules.reduce((a, m) => a + m.triangles, 0);
    assert.equal(s.maxTriangles, 6000, `${id}: maxTriangles ${s.maxTriangles} is not the documented 6000`);
    assert.ok(total <= 6000, `${id}: ${total} triangles in total (max 6000)`);
    assert.deepEqual(s.materials.filter(m => !/_Neon$/.test(m)), ['Crown | flat colour'], `${id}: materials ${s.materials}`);
    assert.equal(s.exportVertexColor, true);
    assert.equal(s.textures, null);
    assert.deepEqual(s.targetSizeStuds, t, `${id}: targetSizeStuds`);
  });

  test(`${id}: spec status is uploaded and placed in its draft version`, () => {
    const s = read(`assets/specs/${id}.json`);
    assert.match(s.reviewStatus, new RegExp(`uploaded ${UPLOADED(id)}, placed in the Vier Reiche draft ${DRAFT(id)} \\(not published\\)`));
    assert.match(s.reviewStatus, /no walk test in Vier Reiche/);
    assert.doesNotMatch(s.reviewStatus, /walk-tested|not placed|not uploaded/);
    assert.match(s.approval, new RegExp(`uploaded ${UPLOADED(id)} and placed in the Vier Reiche draft \\(${DRAFT(id)}, not published\\)`));
    assert.match(s.approval, /no approval of the design is recorded/);
    assert.doesNotMatch(s.approval, /not imported|not uploaded|not placed/);
    assert.match(s.colour.studioStatus, new RegExp(`uploaded ${UPLOADED(id)} \\(Model ${MODEL_IDS[id]}\\); placed in the Vier Reiche draft ${DRAFT(id)}`));
    assert.doesNotMatch(s.colour.studioStatus, /not uploaded|not placed|never opened/);
    assert.match(s.front, /-Y/);
    if (!isFirst(id)) assert.match(s.front, FRONT[names[i]]);
    if (!isFirst(id)) assert.deepEqual(s.colour.glowMeshes, isLast(id) ? (GLOW_LAST[names[i]] ?? []) : (names[i] === 'street-lantern' ? ['lantern-glow'] : []));
    if (isLast(id)) {
      // the review author of the build record is kept per prop (no blanket claim) and the collision statement matches the placement
      assert.match(s.reviewStatus, /build review: .*(building agent|orchestrating session|stall rework agent)/);
      const kind = PLACED[names[i]][4];
      if (kind === 'none') assert.match(s.colour.studioStatus, /placed without collision \(wall-hung or wall-leaning prop\)/);
      else if (kind === 'posts') assert.match(s.colour.studioStatus, /stand-in collision Parts for its two front posts only/);
      else assert.match(s.colour.studioStatus, /placed with hand-set invisible stand-in collision Parts, not the spec collision proxies/);
    }
  });

  test(`${id}: sidecar uses only the allowed keys and states the review status`, () => {
    const s = read(`assets/catalog/models/${id}.json`);
    assert.equal(s.id, id);
    assert.ok(typeof s.summary === 'string' && s.summary.length > 20);
    assert.equal(s.category, 'prop');
    assert.deepEqual(s.realms, ['human']);
    assert.ok(Array.isArray(s.tags) && s.tags.length >= 3 && s.tags.every(x => x === x.toLowerCase()));
    assert.ok(s.placement && Object.keys(s.placement).length > 0);
    for (const k of Object.keys(s.placement)) assert.ok(PLACEMENT_KEYS.includes(k), `${id}: placement key ${k}`);
    for (const k of ['collision', 'usage']) assert.ok(!(k in s), `${id}: sidecar must not have ${k}`);
    assert.match(s.notes, new RegExp(`assets/specs/${id}\\.json`));
    for (const g of [...(s.placement.goesWith ?? []), ...(s.placement.avoidWith ?? [])]) assert.ok(ids.includes(g), `${id}: unknown placement partner ${g}`);
  });

  test(`${id}: sidecar records the upload and the draft placement`, () => {
    const s = read(`assets/catalog/models/${id}.json`);
    assert.deepEqual(s.ids, [{type: 'Model', id: MODEL_IDS[id], state: 'current'}]);
    assert.match(s.notes, new RegExp(`Uploaded ${UPLOADED(id)}`));
    assert.match(s.notes, /no walk test in Vier Reiche/);
    assert.match(s.notes, /No approval of the design is recorded/);
    assert.doesNotMatch(s.notes, /Not placed|not placed|Built only|walk-tested|loot unaffected/);
    assert.equal(s.placed.date, UPLOADED(id));
    assert.ok(s.placed.place.includes(`Vier Reiche 76842038277632 (draft ${DRAFT(id)}, not published)`), `${id}: placed.place ${s.placed.place}`);
    assert.match(s.placed.evidence, /no walk test in Vier Reiche/);
    if (isFirst(id)) {
      assert.match(s.notes, /Effect on b32 loot untested/);
      assert.match(s.placed.evidence, /effect on b32 loot untested/);
    } else if (!isLast(id)) {
      assert.match(s.notes, /Collision folder/);
      assert.doesNotMatch(s.notes + s.placed.evidence, /loot untested/);
      assert.match(s.placed.evidence, /house-local \(x, z\) = \(-?\d+, \d+\), yaw 0/);
    } else {
      // decimals, negative z, non-zero yaw and a per-prop collision statement
      const [m, x, z, yaw, kind] = PLACED[names[i]];
      const pos = `house-local \\(x, z\\) = \\(${x}, ${z}\\), yaw ${yaw}`;
      assert.match(s.placed.evidence, new RegExp(`Placed as p0${m} in village_muehlfurt\\.Props.*${pos}`));
      assert.match(s.notes, new RegExp(`as p0${m}: .*${pos}`));
      assert.doesNotMatch(s.notes + s.placed.evidence, /loot untested/);
      if (kind === 'none') {
        assert.match(s.notes, /no collision in the place/);
        assert.match(s.placed.evidence, /no collision \(wall prop\)/);
        assert.doesNotMatch(s.notes, /Collision folder/);
      } else {
        assert.match(s.notes, /Collision folder/);
        assert.match(s.placed.evidence, /stand-in Parts in a Collision folder/);
      }
      if (names[i] === 'wall-lantern') assert.match(s.notes, /PointLight \(colour 255,175,90, range 18, brightness 1\.3\)/);
      if (names[i] === 'oven') assert.match(s.notes, /FireAnchor_S_village_muehlfurt_oven, tagged EldoriaFx/);
    }
  });
}

test('fireplace sidecar records the v141 change (fire kit instead of the static PointLight)', () => {
  const s = read('assets/catalog/models/env-crown-prop-fireplace.json');
  for (const x of [s.notes, s.placed.evidence]) {
    assert.match(x, /v141/);
    assert.match(x, /EldoriaFx|fire kit/);
  }
  assert.match(s.notes, /HearthLight/);
  assert.doesNotMatch(s.placed.evidence, /with a PointLight/);
});

test('street lantern sidecar records the place-only light and that the asset has none', () => {
  const s = read('assets/catalog/models/env-crown-prop-street-lantern.json');
  assert.match(s.notes, /asset itself still carries no light source/);
  assert.match(s.placed.evidence, /range 18, brightness 1\.3/);
});

// exports are git-ignored (CI has no Blender): the GLB test skips when they are absent, the spec and sidecar tests above never skip
test('every non-_Neon primitive of the env-crown-prop-* GLBs has COLOR_0', t => {
  let checked = 0;
  for (const id of ids) {
    const f = path.join(root, 'assets', 'export', `${id}.glb`);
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
  if (!checked) return t.skip('no env-crown-prop exports on disk');
  console.log(`crown-props: ${checked} non-Neon primitives with COLOR_0`);
});

// pivot of the four village props, the market table and the rope: lowest point on the floor (z = 0, glTF y = 0) and centred in x (needs the git-ignored export, skipped without it)
test('the village props, market table and rope stand on the floor (glTF min y = 0) and are centred in x', t => {
  let checked = 0;
  for (const n of ['signpost', 'shop-sign', 'notice-board', 'hay-bales', 'market-table', 'rope']) {
    const f = path.join(root, 'assets', 'export', `env-crown-prop-${n}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    let lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (const m of j.meshes) for (const p of m.primitives) {
      const a = j.accessors[p.attributes.POSITION];
      for (let k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], a.min[k]); hi[k] = Math.max(hi[k], a.max[k]); }
    }
    assert.ok(Math.abs(lo[1]) < 0.02, `${n}: lowest point ${lo[1]} (floor must be 0)`);
    assert.ok(Math.abs(lo[0] + hi[0]) / 2 < 0.05, `${n}: x not centred (${lo[0]}..${hi[0]})`);
    checked++;
  }
  if (!checked) return t.skip('no village prop exports on disk');
});

// pivot of the wall props: back face on the wall (Blender y = 0, glTF min z = 0), lowest point at glTF y = 0, centred in x
test('the wall props have their pivot on the back face (glTF min z = 0, min y = 0)', t => {
  let checked = 0;
  for (const n of WALL_PROPS) {
    const f = path.join(root, 'assets', 'export', `env-crown-prop-${n}.glb`);
    if (!fs.existsSync(f)) continue;
    const j = readGlb(f);
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (const m of j.meshes) for (const p of m.primitives) {
      const a = j.accessors[p.attributes.POSITION];
      for (let k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], a.min[k]); hi[k] = Math.max(hi[k], a.max[k]); }
    }
    assert.ok(Math.abs(lo[2]) < 0.02, `${n}: back face at ${lo[2]} (wall must be 0)`);
    assert.ok(Math.abs(lo[1]) < 0.02, `${n}: lowest point ${lo[1]} (must be 0)`);
    assert.ok(Math.abs(lo[0] + hi[0]) / 2 < 0.05, `${n}: x not centred (${lo[0]}..${hi[0]})`);
    checked++;
  }
  if (!checked) return t.skip('no wall prop exports on disk');
});

function bounds(n) {
  const f = path.join(root, 'assets', 'export', `env-crown-prop-${n}.glb`);
  if (!fs.existsSync(f)) return null;
  const j = readGlb(f);
  const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
  for (const m of j.meshes) for (const p of m.primitives) {
    const a = j.accessors[p.attributes.POSITION];
    for (let k = 0; k < 3; k++) { lo[k] = Math.min(lo[k], a.min[k]); hi[k] = Math.max(hi[k], a.max[k]); }
  }
  return {lo, hi};
}

// pole pennant: pole foot on the floor at x = 0, z = 0 (Blender y); the cloth points to +X
test('the pennant has its pivot at the pole foot (glTF min y = 0, pole at x = 0, pennant to +X)', t => {
  const b = bounds('pennant');
  if (!b) return t.skip('no pennant export on disk');
  assert.ok(Math.abs(b.lo[1]) < 0.02, `lowest point ${b.lo[1]} (must be 0)`);
  assert.ok(b.lo[0] > -0.6 && b.lo[0] < -0.3 && b.hi[0] > 5.5, `x ${b.lo[0]}..${b.hi[0]}`);
  assert.ok(Math.abs(b.lo[2] + b.hi[2]) / 2 < 0.05, `pole not centred in depth (${b.lo[2]}..${b.hi[2]})`);
});

// bunting: pivot at the middle of the hook line, everything hangs below it, centred in x
test('the bunting hangs below its pivot (glTF max y near 0, min y below 0, centred in x)', t => {
  const b = bounds('bunting');
  if (!b) return t.skip('no bunting export on disk');
  assert.ok(b.hi[1] > 0 && b.hi[1] < 0.3, `top ${b.hi[1]} (the hooks sit at 0)`);
  assert.ok(b.lo[1] < -4, `lowest point ${b.lo[1]} (hangs below the pivot)`);
  assert.ok(Math.abs(b.lo[0] + b.hi[0]) / 2 < 0.05, `x not centred (${b.lo[0]}..${b.hi[0]})`);
});

// stall cover: the cloth keeps the market stall pivot (centred, floating) and the separate mesh `posts` stands at the stall front post places down to z = 0; the stall sides rack is a freestanding floor prop
test('the stall cover cloth floats above the stall floor, its posts reach z = 0 and the stall sides rack stands on the floor', t => {
  let checked = 0;
  const f = path.join(root, 'assets', 'export', 'env-crown-prop-stall-cover.glb');
  if (fs.existsSync(f)) {
    const j = readGlb(f);
    const posts = j.meshes.filter(m => / posts$/.test(m.name));
    assert.equal(posts.length, 1, 'one mesh named posts');
    const lo = [Infinity, Infinity, Infinity], hi = [-Infinity, -Infinity, -Infinity];
    for (const m of j.meshes) {
      const l = [Infinity, Infinity, Infinity], h = [-Infinity, -Infinity, -Infinity];
      for (const p of m.primitives) { const a = j.accessors[p.attributes.POSITION]; for (let k = 0; k < 3; k++) { l[k] = Math.min(l[k], a.min[k]); h[k] = Math.max(h[k], a.max[k]); lo[k] = Math.min(lo[k], a.min[k]); hi[k] = Math.max(hi[k], a.max[k]); } }
      if (/ posts$/.test(m.name)) assert.ok(Math.abs(l[1]) < 0.02, `posts lowest point ${l[1]} (must reach z = 0)`);
      else assert.ok(l[1] > 2, `${m.name}: lowest point ${l[1]} (the cloth floats above the stall floor)`);
    }
    assert.ok(Math.abs(lo[0] + hi[0]) / 2 < 0.05, `x not centred (${lo[0]}..${hi[0]})`);
    assert.ok(Math.abs(lo[2] + hi[2]) / 2 < 0.1, `depth not centred on the stall (${lo[2]}..${hi[2]})`);
    checked++;
  }
  const b = bounds('stall-sides');
  if (b) {
    assert.ok(Math.abs(b.lo[1]) < 0.02, `stall-sides: lowest point ${b.lo[1]} (floor must be 0)`);
    assert.ok(Math.abs(b.lo[0] + b.hi[0]) / 2 < 0.05, `stall-sides: x not centred (${b.lo[0]}..${b.hi[0]})`);
    checked++;
  }
  if (!checked) return t.skip('no stall part exports on disk');
});

function findPython() {
  for (const cmd of [['py', '-I'], ['python3', '-I'], ['python', '-I']]) {
    const r = spawnSync(cmd[0], [...cmd.slice(1), '--version'], {encoding: 'utf8'});
    if (r.status === 0) return cmd;
  }
  return null;
}

test('the fireplace fits the Crown townhouse main room (plan check, no Blender, never skipped)', () => {
  const py = findPython();
  assert.ok(py, 'no Python interpreter (py -I / python3 -I / python -I) on PATH: the crown props fit check cannot run');
  const r = spawnSync(py[0], [...py.slice(1), 'tools/gen/crown_props_defs.py', '--check'], {encoding: 'utf8', cwd: root});
  assert.equal(r.status, 0, r.stdout + r.stderr);
  assert.match(r.stdout, /crown props fit OK/);
});
