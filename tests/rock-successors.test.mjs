import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const spec = JSON.parse(text('assets/specs/robelior-rock-successors.json'));
const kit = JSON.parse(text('assets/specs/robelior-rock-kit.json'));
const asset = id => spec.assets.find(a => a.id === id);
const CLIFF_IDS = Array.from({length: 17}, (_, i) => `ENV-${770 + i}`);
const CLIFF = CLIFF_IDS.slice(3);
// grouped props: realm, nominal size, replaced modules, collision hulls, own Neon mesh
const PROPS = {
  'ENV-787': ['orc', [7.9, 6.4, 3.6], ['env-toyorc-rock-small'], 3, false],
  'ENV-788': ['orc', [10.1, 8.7, 3.8], ['env-toyorc-sulfur-vent'], 1, false],
  'ENV-789': ['orc', [22.5, 17, 4], ['env-ashlands-lava-crust-rock', 'env-toyorc-lava-crust-rock'], 7, true],
  'ENV-790': ['dwarf', [6.1, 4.4, 4], ['env-toydwarf-rock-snow-small'], 2, false],
  'ENV-791': ['dwarf', [11.7, 7.5, 4.5], ['env-toy-rock-boulder-a'], 4, false],
  'ENV-792': ['dwarf', [5.1, 4, 3], ['env-toy-rock-chunk-a'], 2, false],
  'ENV-793': ['dwarf', [4.3, 2.9, 1.3], ['env-toy-rock-group-a'], 0, false],
  'ENV-794': ['dwarf', [10.8, 6.8, 3.2], ['env-toy-rock-outcrop-a'], 4, false],
  'ENV-795': ['dwarf', [13.2, 3.8, 0.7], ['env-toy-rock-stepping-a'], 4, false],
  'ENV-796': ['dwarf', [3.3, 2.9, 0.35], ['env-toy-pebbles-a'], 0, false],
  'ENV-797': ['orc', [10.9, 10.3, 0.6], ['env-veg-ember-crust'], 0, true],
  'ENV-798': ['orc', [13.9, 13.1, 0.6], ['env-toy-orc-ember-crust-a'], 0, true],
  'ENV-799': ['orc', [10, 8.2, 11], ['env-toyorc-rock-spikes'], 8, false],
  'ENV-800': ['orc', [17, 19.2, 18.4], ['env-ashlands-obsidian-shards', 'env-toyorc-obsidian-shards'], 14, false],
  'ENV-805': ['orc', [6.66, 5.86, 4.7], ['env-toyorc-crystal-red-a'], 7, false],
  'ENV-806': ['orc', [5.96, 3.99, 5], ['env-toyorc-crystal-red-b'], 5, false],
  'ENV-807': ['orc', [6.19, 4.17, 2.93], ['env-toyorc-crystal-red-c'], 9, false],
  'ENV-808': ['dwarf', [7, 6.44, 4.09], ['env-veg-ice-crystal-a'], 0, false],
  'ENV-809': ['dwarf', [6.79, 6.25, 4.35], ['env-veg-ice-crystal-b'], 0, false],
  'ENV-810': ['orc', [6.6, 6.53, 4.74], ['env-veg-ember-crystal'], 0, false],
};
const CRYSTALS = ['ENV-805', 'ENV-806', 'ENV-807', 'ENV-808', 'ENV-809', 'ENV-810'];
const NEEDLE = ['ENV-801', 'ENV-802', 'ENV-803'];
const TEE = 'ENV-804';
const BROWS = ['ENV-811', 'ENV-812'];
const POSTERN = 'ENV-813';
const IDS = [...CLIFF_IDS, ...Object.keys(PROPS), ...NEEDLE, TEE, ...BROWS, POSTERN].sort();
const ORC = ['ENV-770', 'ENV-772', ...NEEDLE, TEE, ...Object.keys(PROPS).filter(id => PROPS[id][0] === 'orc')];
const GRASS = CLIFF.slice(0, 7);
const SNOW = CLIFF.slice(7);
const LONG = ['ENV-773', 'ENV-778', 'ENV-780', 'ENV-785'];
const sibling = id => SNOW.includes(id) ? GRASS[SNOW.indexOf(id)] : id;

test('the successors have their own ids, outside of the rock kit', () => {
  assert.deepEqual(spec.assets.map(a => a.id), IDS);
  assert.equal(new Set(spec.assets.map(a => a.name)).size, IDS.length);
  for (const a of kit.assets) assert.ok(!IDS.includes(a.id), a.id);
  assert.ok(fs.existsSync(new URL(`../${spec.source}`, import.meta.url)));
});

// visual Model assets on Roblox
const ASSET_IDS = {
  'ENV-770': '98198404978229', 'ENV-771': '95153374056913', 'ENV-772': '106254009482030',
  'ENV-773': '108403095488021', 'ENV-774': '104885028824149', 'ENV-775': '96456265088557',
  'ENV-776': '139934690602028', 'ENV-777': '126609824907807', 'ENV-778': '117756317148146',
  'ENV-779': '128316140472528', 'ENV-780': '100646052333987', 'ENV-781': '127270208444892',
  'ENV-782': '136063349257190', 'ENV-783': '97293400930914', 'ENV-784': '119249568645987',
  'ENV-785': '101034878380162', 'ENV-786': '95190602157061', 'ENV-787': '72486613239650',
  'ENV-788': '86428034851881', 'ENV-789': '114380313644760', 'ENV-790': '126570575302122',
  'ENV-791': '105676022400183', 'ENV-792': '138953770791608', 'ENV-793': '134448022185951',
  'ENV-794': '84026043620461', 'ENV-795': '97330553804094', 'ENV-796': '134520946271502',
  'ENV-797': '70404214605119', 'ENV-798': '128682572923626', 'ENV-799': '102961350880486',
  'ENV-800': '110491010203274', 'ENV-801': '109491047710172', 'ENV-802': '100849795584452',
  'ENV-803': '137124531737397', 'ENV-804': '81388252592065', 'ENV-805': '85859604959705',
  'ENV-806': '132447526863990', 'ENV-807': '99755657051688', 'ENV-808': '72354705702954',
  'ENV-809': '129166295447556', 'ENV-810': '73676099521416', 'ENV-811': '86678689721166',
  'ENV-812': '109212707747795', 'ENV-813': '94317053748516',
};

// collision Model assets on Roblox; modules without collision have none
const COLLISION_IDS = {
  'ENV-770': '83505565784661', 'ENV-771': '89621667249719', 'ENV-772': '94529845220072',
  'ENV-773': '126916749540178', 'ENV-774': '104100686000709', 'ENV-775': '93279807603167',
  'ENV-776': '135849465144373', 'ENV-777': '122821014415464', 'ENV-778': '103941770979645',
  'ENV-779': '115759652120749', 'ENV-780': '135085896338361', 'ENV-781': '125698317731537',
  'ENV-782': '112708641384194', 'ENV-783': '82724825783355', 'ENV-784': '98270367027473',
  'ENV-785': '126623949701080', 'ENV-786': '138255313325016', 'ENV-787': '111323866130543',
  'ENV-788': '81292832591595', 'ENV-789': '116394032065362', 'ENV-790': '116674063949863',
  'ENV-791': '77243312194675', 'ENV-792': '118339052161289', 'ENV-794': '139014320232242',
  'ENV-795': '138800761811191', 'ENV-799': '123063091341096', 'ENV-800': '99720248174487',
  'ENV-801': '86696828737000', 'ENV-802': '84536555002482', 'ENV-803': '119361181200442',
  'ENV-804': '112147741735344', 'ENV-805': '140148640913120', 'ENV-806': '101222346825844',
  'ENV-807': '120164171729721', 'ENV-811': '121586004490841', 'ENV-812': '121749071083536',
  'ENV-813': '95243014156091',
};
// collision assets overwritten together with all visual meshes on 2026-12-30
const UPDATED_COLLISION = ['ENV-770', 'ENV-788', 'ENV-789', 'ENV-801', 'ENV-802', 'ENV-811', 'ENV-812'];
// overwritten a second time on 2026-12-30 (revision 3) for the later source change
const SECOND_VISUAL = [770, 772, 787, 788, 789, 797, 798, 799, 800, 801, 802, 803, 805, 806, 807, 810, 811, 812].map(n => `ENV-${n}`);
const SECOND_COLLISION = ['ENV-811', 'ENV-812'];
// source changed after that upload: the asset on Roblox is older than the local GLB
const NEWER_VISUAL = ['ENV-788'];
const NEWER_COLLISION = [];
const NO_COLLISION = ['ENV-793', 'ENV-796', 'ENV-797', 'ENV-798', 'ENV-808', 'ENV-809', 'ENV-810'];

test('sidecars are valid, name the people and record exactly the uploaded assets', () => {
  assert.deepEqual(Object.keys(ASSET_IDS), IDS);
  assert.deepEqual(Object.keys(COLLISION_IDS), IDS.filter(id => !NO_COLLISION.includes(id)));
  const all = [...Object.values(ASSET_IDS), ...Object.values(COLLISION_IDS)];
  assert.equal(new Set(all).size, all.length, 'an asset id is used twice');
  const rows = text('assets/catalog/roblox-rock-successor-asset-ids.md').split(/\r?\n/).map(l => l.split('|').map(c => c.trim()));
  for (const id of IDS) {
    const s = JSON.parse(text(`assets/catalog/models/${id}.json`));
    assert.deepEqual(validateSidecar(s, `${id}.json`), []);
    assert.deepEqual(s.realms, [asset(id).realm]);
    assert.equal(s.realms[0], ORC.includes(id) ? 'orc' : 'dwarf');
    const collision = COLLISION_IDS[id];
    assert.equal(asset(id).collision.proxies.length === 0, !collision, id);
    assert.deepEqual(s.ids, [{type: 'Model', id: ASSET_IDS[id], state: 'current', name: 'visual'},
      ...(collision ? [{type: 'Model', id: collision, state: 'current', name: 'collision'}] : [])]);
    assert.match(s.notes, collision ? /hochgeladen, nicht platziert: visual mesh and collision GLB uploaded to Roblox, not placed/
      : /hochgeladen, nicht platziert: visual mesh uploaded to Roblox, collision none, not placed/);
    assert.match(s.notes, UPDATED_COLLISION.includes(id) ? /Visual asset and collision asset updated in place 2026-12-30/
      : collision ? /Visual asset \(collision asset unchanged since 2026-12-29\) updated in place 2026-12-30/ : /Visual asset updated in place 2026-12-30/, id);
    assert.match(s.notes, /Load check 2026-12-30: InsertService:LoadAsset/, id);
    assert.doesNotMatch(s.notes, /recheck pending/, id);
    if (!NEWER_VISUAL.includes(id)) assert.doesNotMatch(s.notes, /older than|of that version/, id);
    else {
      assert.match(s.notes, /loads and measures as in the spec of that version\./, id);
      assert.ok(s.notes.includes(`The uploaded ${NEWER_COLLISION.includes(id) ? 'visual and collision' : 'visual'} asset is older than the local source: later changes are not uploaded`), id);
      assert.equal(s.notes.includes('The uploaded collision asset matches the local source.'), !!collision && !NEWER_COLLISION.includes(id), id);
    }
    const own = rows.filter(r => r[1] === id && r.length === 9);
    assert.equal(own.length, 1, `${id}: rows in the id table`);
    assert.deepEqual(own[0].slice(3, 8), [ASSET_IDS[id], 'Approved', collision ?? 'none', collision ? 'Approved' : '-', 'yes (2026-12-30, current version)'], id);
    assert.ok(s.summary && s.placement.ground && s.tags.length);
  }
});

test('spec, id table and replacement list name the same assets as older than the source', () => {
  const [, visual, collision] = spec.approval.match(/older than the local source .* for visual: ([^;]*); collision: ([^.]*)\./);
  assert.deepEqual(visual.split(', '), NEWER_VISUAL);
  assert.equal(collision, 'none');
  const table = text('assets/catalog/roblox-rock-successor-asset-ids.md');
  const section = table.split('## Local source newer than the upload')[1].split('\n## ')[0];
  const rows = section.split(/\r?\n/).filter(l => l.startsWith('| ENV-')).map(l => l.split('|').slice(1, 4).map(c => c.trim()));
  assert.deepEqual(rows, NEWER_VISUAL.map(id => [id, 'older', NO_COLLISION.includes(id) ? 'none' : NEWER_COLLISION.includes(id) ? 'older' : 'same']));
  const doc = text('docs/maps/ROCK-REPLACEMENTS.md');
  assert.doesNotMatch(doc, /Noch nicht hochgeladen/);
  // the part colour stopgap of the older crack meshes must not come back
  for (const d of [table, doc]) assert.doesNotMatch(d, /#FF7878/);
});

const VOLCANO = [770, 772, 787, 788, 789, 797, 798, 799, 800, 801, 802, 803, 804, 805, 806, 807, 810].map(n => `ENV-${n}`);

test('volcano and mountain rock stay separate families', () => {
  const sidecar = id => JSON.parse(text(`assets/catalog/models/${id}.json`));
  const families = id => sidecar(id).tags.filter(t => t === 'volcano' || t === 'mountain');
  for (const id of IDS) {
    const family = VOLCANO.includes(id) ? 'volcano' : 'mountain';
    assert.deepEqual(families(id), [family], id);
    for (const near of sidecar(id).placement.goesWith) assert.deepEqual(families(near), [family], `${id} goes with ${near}`);
  }
});

test('glow cracks stay ember orange and the sulfur is not a glowing mesh', () => {
  const generator = text('tools/gen/kit_rock_successors.py');
  const vein = generator.split('def vein(rng):')[1].split('\ndef ')[0].split('"""')[2];
  const tones = vein.match(/#[0-9A-F]{6}/g);
  assert.deepEqual([...new Set(tones)].sort(), ['#D93C0E', '#E85412', '#F2651A']);
  assert.ok(!('Lava_Neon' in asset('ENV-788').meshes));
});

test('every sulfur tone is orange, not mustard yellow', () => {
  const line = text('tools/gen/kit_rock_successors.py').match(/^SULFUR = .*$/m)[0];
  const tones = line.match(/#[0-9A-F]{6}/g);
  assert.equal(new Set(tones).size, 9);
  for (const tone of tones) {
    const [r, g, b] = [1, 3, 5].map(i => parseInt(tone.slice(i, i + 2), 16));
    assert.ok(r > g && g >= b && 60 * (g - b) / (r - b) <= 25, `${tone}: hue above 25`);
  }
});

test('the upload record has a file hash and a revision for every current asset', () => {
  const rows = text('assets/catalog/roblox-rock-successor-asset-ids.md').split(/\r?\n/).map(l => l.split('|').slice(1, -1).map(c => c.trim()));
  const hashes = rows.filter(r => r.length === 2 && /\.glb$/.test(r[0]));
  const files = IDS.flatMap(id => [`${id}-visual`, ...(NO_COLLISION.includes(id) ? [] : [`${id}-collision`])]);
  assert.deepEqual(hashes.map(r => `${r[0].slice(0, 7)}-${r[0].endsWith('-collision.glb') ? 'collision' : 'visual'}`), files);
  assert.ok(hashes.every(r => /^[0-9a-f]{64}$/.test(r[1])));
  assert.equal(new Set(hashes.map(r => r[1])).size, files.length);
  const revisions = rows.filter(r => r.length === 5 && ['visual', 'collision'].includes(r[1]));
  assert.deepEqual(revisions.map(r => `${r[0]}-${r[1]}`), files);
  for (const [id, part, revision, operation, version] of revisions) {
    const updated = part === 'visual' || UPDATED_COLLISION.includes(id);
    const second = (part === 'visual' ? SECOND_VISUAL : SECOND_COLLISION).includes(id);
    assert.equal(revision, second ? '3' : updated ? '2' : '1', `${id} ${part}`);
    if (!updated) assert.equal(operation, 'not updated', id);
    else assert.match(operation, /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/, `${id} ${part}`);
    assert.match(version, /^\d+$/, `${id} ${part}`);
  }
});

test('sizes and triangles stay in their limits', () => {
  for (const a of spec.assets) assert.ok(a.triangles >= 100 && a.triangles <= 3000, `${a.id}: ${a.triangles}`);
  for (const [id, want] of [['ENV-770', [28, 30, 22]], ['ENV-771', [8, 6, 9]], ['ENV-772', [8, 6, 9]]])
    asset(id).dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - want[i]) <= 2, `${id}: ${v} instead of about ${want[i]}`));
  for (const id of CLIFF) assert.deepEqual(asset(id).dimensionsStuds, [LONG.includes(id) ? 32 : 16, 16, 16]);
});

test('props keep the size, function and collision of the module they replace', () => {
  const built = text('docs/maps/ROCK-REPLACEMENTS.md').split('### Gebaute Teile')[1].split('## Farbvarianten')[0];
  for (const [id, [, size, old, hulls, neon]] of Object.entries(PROPS)) {
    const a = asset(id);
    a.dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - size[i]) <= 0.02, `${id}: ${v} instead of ${size[i]}`));
    assert.deepEqual(a.replaces, old, id);
    for (const o of old) assert.ok(built.split('\n').some(l => l.includes(`\`${o}\``) && l.includes(id)), `${o} -> ${id} is not in the list`);
    assert.equal(a.collision.proxies.length, hulls, id);
    assert.equal(a.collision.export === null, hulls === 0, id);
    assert.equal('Lava_Neon' in a.meshes, neon, id);
    for (const p of a.collision.proxies) for (let i = 0; i < 3; i++)
      assert.ok(p.minStuds[i] >= (i < 2 ? -size[i] / 2 : 0) - 0.02 && p.maxStuds[i] <= (i < 2 ? size[i] / 2 : size[2]) + 0.02, `${id}: ${p.name} leaves the visible rock`);
  }
});

test('the needle stacks on the seats of the old spire and still carries the forge crown', () => {
  const [base, shaft, top] = NEEDLE.map(asset);
  assert.deepEqual([base, shaft, top].map(a => a.stack.seatStuds), [32, 48, null]);
  assert.deepEqual(base.stack.carries, ['ENV-802']);
  assert.deepEqual(shaft.stack.carries, ['ENV-803', 'env-toyorc-spire-crown']);
  assert.deepEqual([shaft, top].map(a => a.stack.standsOn), ['ENV-801', 'ENV-802']);
  assert.ok('forge crown' in shaft.stack.fits && 'ENV-802' in base.stack.fits);
  // old sizes: base 39 x 42 x 36, shaft 17 x 16 x 48, whole spire 117.5
  base.dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - [40, 42, 36][i]) <= 1, `base ${v}`));
  shaft.dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - [16, 16, 48][i]) <= 0.02, `shaft ${v}`));
  // the same six columns go through the joint of shaft and top; every column has its own hull, on the shaft up to the seat
  const columns = (a, name) => a.collision.proxies.filter(p => p.name.startsWith(name));
  assert.equal(columns(shaft, 'seat-').length, 6);
  assert.equal(columns(top, 'column-').length, 6);
  columns(shaft, 'seat-').forEach(p => assert.ok(Math.abs(p.maxStuds[2] - 48) <= 0.01, `${p.name}: ${p.maxStuds[2]}`));
  // the base carries the shaft on seven columns under its own foot, not on one plain core
  assert.equal(columns(base, 'seat-').length, 7);
  columns(base, 'seat-').forEach(p => assert.ok(Math.abs(p.maxStuds[2] - 32) <= 0.01, `${p.name}: ${p.maxStuds[2]}`));
  const height = 32 + 48 + top.dimensionsStuds[2];
  assert.ok(Math.abs(height - 117.5) / 117.5 < 0.05, `stack ${height}`);
  for (const a of [base, shaft]) for (const p of a.collision.proxies) assert.ok(p.maxStuds[2] <= a.stack.seatStuds + 0.01, `${a.id}: ${p.name} above the seat`);
  assert.ok('Lava_Neon' in base.meshes && 'Lava_Neon' in shaft.meshes);
  const built = text('docs/maps/ROCK-REPLACEMENTS.md').split('### Gebaute Teile')[1].split('## Farbvarianten')[0];
  for (const o of ['env-ashlands-obsidian-spire', 'env-toyorc-spire-base', 'env-toyorc-spire-shaft']) assert.ok(built.includes(`\`${o}\``), o);
});

test('small crystals do not glow, as their old specs say', () => {
  for (const id of CRYSTALS) {
    const a = asset(id);
    assert.deepEqual(Object.keys(a.meshes).filter(k => k.includes('Neon')), [], id);
    assert.match(a.notes, /not glowing/, id);
    const old = JSON.parse(text(`assets/specs/${a.replaces[0]}.json`));
    assert.equal(a.collision.proxies.length > 0, old.collision.proxies.length > 0, `${id}: collision differs from the old module`);
  }
});

test('the lava junction has the ports of the old one and of the kit channel', () => {
  const a = asset(TEE);
  const old = JSON.parse(text('assets/specs/env-toyorc-lava-tee.json'));
  assert.deepEqual(a.replaces, [old.id]);
  const key = p => p.join(',');
  assert.deepEqual(a.lavaPorts.map(p => key(p.positionStuds)).sort(), old.grid.sockets.map(p => key(p.position)).sort());
  for (const p of a.lavaPorts) assert.equal(p.halfWidthStuds, 6.2);
  assert.ok(a.portOutlineOffStuds < 0.12, `${a.portOutlineOffStuds} studs off the kit outline`);
  a.dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - [32.3, 32.6, 10][i]) <= 0.5, `${v}`));
  for (const k of ['LavaEdge_Neon', 'Lava_Neon', 'LavaCore_Neon']) assert.ok(k in a.meshes, k);
  const hazards = a.collision.proxies.filter(p => p.name.startsWith('lava-hazard-'));
  assert.equal(hazards.length, 2);
  // the solid banks leave the lava free
  for (const b of a.collision.proxies.filter(p => p.name.startsWith('bank-')))
    for (const h of hazards) assert.ok([0, 1].some(i => b.minStuds[i] >= h.maxStuds[i] || b.maxStuds[i] <= h.minStuds[i]), `${b.name} in ${h.name}`);
  assert.ok(text('docs/maps/ROCK-REPLACEMENTS.md').includes(`\`${old.id}\` | ${TEE}`));
});

test('the lava junction names two effect markers above its lava, inside the lava volumes', () => {
  const a = asset(TEE);
  assert.deepEqual(a.anchors.map(k => k.name), ['LavaAnchor_main', 'LavaAnchor_arm']);
  const notes = JSON.parse(text(`assets/catalog/models/${TEE}.json`)).notes;
  a.anchors.forEach(k => {
    const [width, thick, length] = k.sizeStuds, along = k.direction[0] ? 0 : 1;
    assert.equal(Math.hypot(...k.direction), 1);
    const half = [0, 0];
    half[along] = length / 2;
    half[1 - along] = width / 2;
    assert.ok(k.positionStuds[2] + thick / 2 > 2.6, 'above the hazard volume, so above the lava');
    for (const ax of [0, 1]) assert.ok(Math.abs(k.positionStuds[ax]) + half[ax] <= 16.01, `${k.name} leaves the cell`);
    assert.ok(width <= 2 * 6.2, `${k.name} is wider than the port`);
    assert.ok(notes.includes(`Anchor ${k.name} at`) && notes.includes(`${width} wide (Size.X)`) && notes.includes(`${length} long (Size.Z)`), k.name);
  });
});

test('no grass on the postern, only snow', () => {
  assert.doesNotMatch(JSON.stringify([asset(POSTERN).notes, JSON.parse(text(`assets/catalog/models/${POSTERN}.json`)).summary]), /grass/);
});

test('the brow run covers the old width without an end piece', () => {
  const old = JSON.parse(text('assets/specs/env-dwarfkit-rock-brow.json'));
  for (const id of BROWS) {
    const a = asset(id);
    assert.ok(a.replaces.includes(old.id) && a.replaces.includes('env-toypeak-brow-a'), id);
    assert.deepEqual(a.dimensionsStuds, [56, 32, 32], id);
    assert.equal(a.run.pitchStuds, 48);
    assert.equal(a.run.pastJointStuds, 4);
    assert.ok(a.run.overhangStuds >= 8, `${id}: overhang ${a.run.overhangStuds}`);
    assert.ok(a.collision.proxies.length > 0, id);
    assert.match(JSON.parse(text(`assets/catalog/models/${id}.json`)).notes, /48 studs apart/);
  }
  assert.ok(3 * 48 + 2 * 4 >= 150);
});

test('the postern keeps the door of the old one clear', () => {
  const a = asset(POSTERN);
  const old = JSON.parse(text('assets/specs/env-dwarfkit-rock-postern.json'));
  assert.ok(a.replaces.includes(old.id));
  const [door] = a.passable, [was] = old.collisionSpec.passable;
  assert.deepEqual([door.sizeStuds, door.centerStuds], [was.sizeStuds, was.centerStuds]);
  const [right, left, top] = door.clearRightLeftTopStuds;
  assert.ok(right >= 5 && left >= 5 && top >= 12, `${door.clearRightLeftTopStuds}`);
  assert.ok(right + left <= 16 && top <= 16, 'the opening is still a door');
  a.dimensionsStuds.forEach((v, i) => assert.ok(Math.abs(v - old.dimensions[i]) <= 1, `${v}`));
  const lo = door.centerStuds.map((c, i) => c - door.sizeStuds[i] / 2), hi = door.centerStuds.map((c, i) => c + door.sizeStuds[i] / 2);
  for (const side of ['left', 'right', 'above']) assert.ok(a.collision.proxies.some(p => p.name.startsWith(side)), side);
  // hull bounds apart from the door volume on at least one axis
  for (const p of a.collision.proxies) assert.ok([0, 1, 2].some(i => p.minStuds[i] >= hi[i] - 0.01 || p.maxStuds[i] <= lo[i] + 0.01), `${p.name} in the door`);
  assert.match(JSON.parse(text(`assets/catalog/models/${POSTERN}.json`)).notes, /frame .* is lost/);
});

test('the vent has a smoke anchor over its hole, the stepping stones are flat and walkable', () => {
  const [smoke] = asset('ENV-788').anchors;
  assert.equal(smoke.name, 'smoke');
  assert.deepEqual(smoke.positionStuds.slice(0, 2), [0, 0]);
  assert.match(JSON.parse(text('assets/catalog/models/ENV-788.json')).notes, /Anchor smoke at \[0\.0, 0\.0, 3\.0\]/);
  const [vent] = asset('ENV-788').collision.proxies;
  assert.equal(vent.name, 'vent');
  for (let i = 0; i < 2; i++) assert.ok(vent.minStuds[i] <= -3 && vent.maxStuds[i] >= 3, 'the hull surrounds the vent');
  assert.ok(vent.minStuds[2] <= 0.02 && vent.maxStuds[2] >= 2.9);
  const steps = asset('ENV-795').collision.proxies;
  assert.deepEqual(steps.map(p => p.name), ['step-1', 'step-2', 'step-3', 'step-4']);
  for (const p of steps) assert.ok(p.minStuds[2] < 0.01 && p.maxStuds[2] >= 0.55 && p.maxStuds[2] <= 0.71, p.name);
});

test('the cliff set joins like the old cliff and keeps its walkable top and collision boxes', () => {
  const seams = {'ENV-773': ['x-', 'x+'], 'ENV-774': ['x+'], 'ENV-775': ['x-'], 'ENV-776': ['x-', 'y-'], 'ENV-777': ['x-', 'y+'], 'ENV-778': ['x-', 'x+'], 'ENV-779': ['x-', 'x+']};
  const boxes = {
    'ENV-773': [[-16, -6.6, 0, 16, 8, 16]],
    'ENV-774': [[-7, -6.6, 0, 8, 8, 16]],
    'ENV-775': [[-8, -6.6, 0, 7, 8, 16]],
    'ENV-776': [[-8, -6.6, 0, 8, 8, 16], [-6.6, -8, 0, 8, -6.6, 16]],
    'ENV-777': [[-8, -6.6, 0, 6.6, 8, 16]],
    'ENV-778': [[-16, -6.6, 0, 16, 8, 16]],
    'ENV-779': [[-8, -6.6, 0, 8, 8, 16]],
  };
  for (const id of CLIFF) {
    const a = asset(id);
    assert.deepEqual(a.fit.seamFaces, seams[sibling(id)], id);
    assert.deepEqual(a.collision.proxies.map(p => [...p.minStuds, ...p.maxStuds]), boxes[sibling(id)], id);
    assert.equal(a.fit.walkableTopStuds, 16);
    assert.ok(a.fit.visibleTopLowestStuds >= 15.3, `${id}: visible top ${a.fit.visibleTopLowestStuds}`);
    // only the shared joint group touches the joint plane, from the ground to the top
    assert.ok(a.fit.ownRockToJointStuds >= 0.09, `${id}: own rock ${a.fit.ownRockToJointStuds} studs from the joint`);
  }
});

test('cliff modules fill their cell exactly and have a lumpy grass or snow top, no flat slab', () => {
  for (const id of CLIFF) {
    const {boundsStuds: b, capLumpsPerCell: lumps, largestFlatTopShare: flat, cellStuds} = asset(id).fit;
    const half = cellStuds[0] / 2;
    assert.deepEqual(b, {min: [-half, -8, 0], max: [half, 8, 16]}, id);
    assert.equal(b.max[2], 16, `${id}: top height`);
    assert.equal(lumps.length, cellStuds[0] / 16, id);
    // counted on the mesh; a lump shared with the neighbour module counts half
    for (const n of lumps) assert.ok(n >= 3 && n <= 5, `${id}: ${n} cap lumps in a cell`);
    assert.ok(flat > 0 && flat <= 0.2, `${id}: one flat face covers ${flat} of the top`);
  }
});

test('snow modules are the grass siblings in another colour', () => {
  assert.equal(SNOW.length, GRASS.length);
  for (const id of GRASS) assert.equal(asset(id).fit.capMaterial, 'grass', id);
  for (const id of SNOW) {
    const a = asset(id), b = asset(sibling(id));
    assert.equal(a.fit.capMaterial, 'snow', id);
    assert.equal(a.fit.grassSibling, b.id);
    assert.equal(a.name, `${b.name} snow`);
    assert.ok(a.fit.snowTriangles > 100, `${id}: ${a.fit.snowTriangles} snow triangles`);
    assert.equal(a.triangles, b.triangles, id);
    for (const k of ['boundsStuds', 'capLumpsPerCell', 'largestFlatTopShare', 'seamFaces']) assert.deepEqual(a.fit[k], b.fit[k], `${id}: ${k}`);
  }
});

test('the replacement list uses form names and maps the built forms', () => {
  const doc = text('docs/maps/ROCK-REPLACEMENTS.md');
  const built = doc.slice(doc.indexOf('### Gebaute Teile'), doc.indexOf('## Farbvarianten'));
  for (const id of IDS) assert.ok(built.includes(id), id);
  assert.match(built, /schliesst nicht an die alten Module `env-toydwarf-cliff-\*`.*nur ganze Klippenzuege ersetzen/);
  assert.doesNotMatch(doc.replace(built, ''), /ENV-(7[789]\d|8[01]\d)/);
});
