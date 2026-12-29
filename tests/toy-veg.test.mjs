import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath} from 'node:url';

// Toy vegetation batch A (human realm, tools/gen/toy_veg_human.py) and the replacement mapping doc.
// Own table, independent of the fixed counts of toy-nature.test.mjs. id: [triangle cap, sidecar category, kind]
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const GENERATOR = 'tools/gen/toy_veg_human.py';
const REVIEW_DATES = ['2026-12-28'];       // the implementing agent's review date, if any; never an owner review
const batchA = {
  'env-toy-birch-a': [1000, 'vegetation', 'tree'], 'env-toy-birch-b': [1000, 'vegetation', 'tree'], 'env-toy-birch-small-a': [600, 'vegetation', 'tree'],
  'env-toy-willow-a': [1000, 'vegetation', 'tree'], 'env-toy-fruit-tree-a': [1000, 'vegetation', 'tree'],
  'env-toy-hazel-a': [500, 'vegetation', 'shrub'], 'env-toy-hazel-b': [500, 'vegetation', 'shrub'], 'env-toy-holly-a': [700, 'vegetation', 'shrub'],
  'env-toy-holly-b': [700, 'vegetation', 'shrub'], 'env-toy-berry-bush-a': [500, 'vegetation', 'shrub'], 'env-toy-berry-bush-b': [500, 'vegetation', 'shrub'],
  'env-toy-bramble-a': [900, 'vegetation', 'shrub'], 'env-toy-bramble-b': [900, 'vegetation', 'shrub'],
  'env-toy-bluebell-a': [400, 'vegetation', 'flower'], 'env-toy-buttercup-a': [300, 'vegetation', 'flower'], 'env-toy-daisy-a': [350, 'vegetation', 'flower'],
  'env-toy-foxglove-a': [400, 'vegetation', 'flower'], 'env-toy-lavender-a': [650, 'vegetation', 'flower'], 'env-toy-poppy-a': [400, 'vegetation', 'flower'],
  'env-toy-sunflower-a': [400, 'vegetation', 'flower'], 'env-toy-wildmix-a': [800, 'vegetation', 'flower'], 'env-toy-wildmix-b': [800, 'vegetation', 'flower'],
  'env-toy-fern-a': [800, 'vegetation', 'ground'], 'env-toy-fern-b': [800, 'vegetation', 'ground'], 'env-toy-tall-grass-a': [500, 'vegetation', 'ground'],
  'env-toy-clover-a': [500, 'vegetation', 'ground'], 'env-toy-moss-patch-a': [400, 'vegetation', 'ground'], 'env-toy-leaf-litter-a': [400, 'vegetation', 'ground'],
  'env-toy-leaf-litter-b': [400, 'vegetation', 'ground'], 'env-toy-reeds-a': [500, 'vegetation', 'ground'], 'env-toy-cattails-a': [400, 'vegetation', 'ground'],
  'env-toy-lily-pads-a': [500, 'vegetation', 'ground'],
  'env-toy-rock-boulder-a': [400, 'rock', 'rock'], 'env-toy-rock-outcrop-a': [400, 'rock', 'rock'], 'env-toy-rock-standing-a': [400, 'rock', 'rock'],
  'env-toy-rock-stepping-a': [400, 'rock', 'rock'],
};
// Batch B (dwarf realm, tools/gen/toy_veg_dwarf.py): trees keep a trunk proxy, shrubs, flowers and ground plants none.
const GENERATOR_B = 'tools/gen/toy_veg_dwarf.py';
const D = 'env-toy-dwarf-';
const batchB = {
  [D + 'mountain-pine-a']: [800, 'vegetation', 'tree'], [D + 'mountain-pine-a-snow']: [1100, 'vegetation', 'tree'],
  [D + 'mountain-pine-b']: [800, 'vegetation', 'tree'], [D + 'mountain-pine-b-snow']: [1100, 'vegetation', 'tree'],
  [D + 'alpine-willow-a']: [600, 'vegetation', 'shrub'], [D + 'alpine-willow-a-snow']: [900, 'vegetation', 'shrub'],
  [D + 'alpine-willow-b']: [800, 'vegetation', 'shrub'], [D + 'alpine-willow-b-snow']: [1100, 'vegetation', 'shrub'],
  [D + 'frost-birch-a']: [700, 'vegetation', 'tree'], [D + 'frost-birch-a-snow']: [950, 'vegetation', 'tree'],
  [D + 'frost-heather-a']: [850, 'vegetation', 'shrub'], [D + 'frost-heather-b']: [1000, 'vegetation', 'shrub'],
  [D + 'alpine-cushion-a']: [500, 'vegetation', 'ground'], [D + 'edelweiss-a']: [900, 'vegetation', 'flower'], [D + 'gentian-a']: [450, 'vegetation', 'flower'],
  [D + 'frost-fern-a']: [700, 'vegetation', 'ground'], [D + 'snow-grass-a']: [350, 'vegetation', 'ground'], [D + 'snow-grass-b']: [350, 'vegetation', 'ground'],
  [D + 'lichen-patch-a']: [500, 'vegetation', 'ground'], [D + 'pine-litter-a']: [900, 'vegetation', 'ground'],
};
// Batch C (elf realm, tools/gen/toy_veg_elf.py): trees keep a trunk proxy, shrubs, flowers and ground plants none.
const GENERATOR_C = 'tools/gen/toy_veg_elf.py';
const E = 'env-toy-elf-';
const batchC = {
  [E + 'silverleaf-tree-a']: [750, 'vegetation', 'tree'], [E + 'silverleaf-tree-b']: [750, 'vegetation', 'tree'], [E + 'silver-sapling-a']: [500, 'vegetation', 'tree'],
  [E + 'lumen-blossom-tree-a']: [550, 'vegetation', 'tree'], [E + 'moon-willow-a']: [1000, 'vegetation', 'tree'],
  [E + 'lumen-hazel-a']: [800, 'vegetation', 'shrub'], [E + 'starberry-bush-a']: [450, 'vegetation', 'shrub'], [E + 'starberry-bush-b']: [550, 'vegetation', 'shrub'],
  [E + 'moonbell-a']: [550, 'vegetation', 'flower'], [E + 'spirit-lily-a']: [400, 'vegetation', 'flower'], [E + 'starflower-a']: [1250, 'vegetation', 'flower'],
  [E + 'glow-fern-a']: [650, 'vegetation', 'ground'], [E + 'glow-moss-a']: [400, 'vegetation', 'ground'], [E + 'moon-lily-pads-a']: [450, 'vegetation', 'ground'],
  [E + 'petal-litter-a']: [700, 'vegetation', 'ground'], [E + 'silver-grass-a']: [300, 'vegetation', 'ground'], [E + 'silver-grass-b']: [350, 'vegetation', 'ground'],
  [E + 'silver-reeds-a']: [400, 'vegetation', 'ground'],
};
// Batch D1 (orc and burnt plants, tools/gen/toy_veg_orc.py): NOT uploaded (ids: []), so not part of batchAll and the Roblox-id loops. Own assertions below.
// id: [triangle cap, kind, realm]
const GENERATOR_D = 'tools/gen/toy_veg_orc.py';
const O = 'env-toy-orc-', Wr = 'env-toy-war-';
const batchD = {
  [O + 'ash-grass-a']: [250, 'ground', 'orc'], [O + 'ash-grass-b']: [300, 'ground', 'orc'], [O + 'ash-grass-c']: [250, 'ground', 'orc'], [O + 'ash-fern-a']: [600, 'ground', 'orc'],
  [O + 'ash-scrub-a']: [350, 'shrub', 'orc'], [O + 'ash-scrub-b']: [500, 'shrub', 'orc'], [O + 'bone-thorns-a']: [150, 'shrub', 'orc'], [O + 'cinder-litter-a']: [450, 'ground', 'orc'],
  [O + 'ember-bloom-a']: [750, 'flower', 'orc'], [O + 'ember-crust-a']: [250, 'ground', 'orc'], [O + 'ember-reeds-a']: [350, 'ground', 'orc'],
  [O + 'ember-thorn-a']: [600, 'shrub', 'orc'], [O + 'ember-thorn-b']: [800, 'shrub', 'orc'], [O + 'ember-thorn-c']: [950, 'shrub', 'orc'],
  [O + 'fire-poppy-a']: [450, 'flower', 'orc'], [O + 'thorn-tree-a']: [750, 'tree', 'orc'],
  [Wr + 'ash-patch-human-a']: [500, 'ground', 'human'], [Wr + 'ash-patch-dwarf-a']: [400, 'ground', 'dwarf'], [Wr + 'ash-patch-elf-a']: [450, 'ground', 'elf'],
  [Wr + 'branch-pile-a']: [250, 'ground', 'human'], [Wr + 'burnt-bush-a']: [550, 'shrub', 'human'], [Wr + 'burnt-crops-a']: [900, 'ground', 'human'],
  [Wr + 'burnt-crops-b']: [600, 'ground', 'human'], [Wr + 'burnt-hedge-a']: [1050, 'shrub', 'human'], [Wr + 'trampled-crops-a']: [950, 'ground', 'human'],
  [Wr + 'trampled-crops-b']: [600, 'ground', 'human'],
};
const batchAll = {...batchA, ...batchB, ...batchC};
const batchGlb = {...batchAll, ...batchD};
const generatorOf = id => (id in batchD ? GENERATOR_D : id in batchC ? GENERATOR_C : id in batchB ? GENERATOR_B : GENERATOR);
const realmOf = id => (id in batchD ? batchD[id][2] : id in batchC ? 'elf' : id in batchB ? 'dwarf' : 'human');
// Roblox asset ids of the 74 replacement assets (uploaded with the owner's approval, all Approved); the generators copy them from tools/gen/toy_upload_records.py
const uploaded = {
  'env-toy-berry-bush-a': '80123631796007',
  'env-toy-berry-bush-b': '103906662077666',
  'env-toy-birch-a': '84451487130879',
  'env-toy-birch-b': '138551681945130',
  'env-toy-birch-small-a': '115010487769059',
  'env-toy-bluebell-a': '114079701935761',
  'env-toy-bramble-a': '139479816855171',
  'env-toy-bramble-b': '79221904586351',
  'env-toy-buttercup-a': '79591786967025',
  'env-toy-cattails-a': '109063612109653',
  'env-toy-clover-a': '110766635425825',
  'env-toy-daisy-a': '84155504849219',
  'env-toy-dwarf-alpine-cushion-a': '70419161443818',
  'env-toy-dwarf-alpine-willow-a': '96387672199073',
  'env-toy-dwarf-alpine-willow-a-snow': '119002781496748',
  'env-toy-dwarf-alpine-willow-b': '78080749263203',
  'env-toy-dwarf-alpine-willow-b-snow': '138952669165463',
  'env-toy-dwarf-edelweiss-a': '117646258982687',
  'env-toy-dwarf-frost-birch-a': '79539403897316',
  'env-toy-dwarf-frost-birch-a-snow': '136678102237424',
  'env-toy-dwarf-frost-fern-a': '136114330957894',
  'env-toy-dwarf-frost-heather-a': '101944185228524',
  'env-toy-dwarf-frost-heather-b': '125023490349535',
  'env-toy-dwarf-gentian-a': '128525425140313',
  'env-toy-dwarf-lichen-patch-a': '112131531990064',
  'env-toy-dwarf-mountain-pine-a': '81623544254250',
  'env-toy-dwarf-mountain-pine-a-snow': '93009795501826',
  'env-toy-dwarf-mountain-pine-b': '110546519086846',
  'env-toy-dwarf-mountain-pine-b-snow': '110407609743758',
  'env-toy-dwarf-pine-litter-a': '88584771905234',
  'env-toy-dwarf-snow-grass-a': '70369773636855',
  'env-toy-dwarf-snow-grass-b': '118930746418940',
  'env-toy-elf-glow-fern-a': '105130925263459',
  'env-toy-elf-glow-moss-a': '75925140392281',
  'env-toy-elf-lumen-blossom-tree-a': '72441098333671',
  'env-toy-elf-lumen-hazel-a': '133025473013378',
  'env-toy-elf-moon-lily-pads-a': '134446683553881',
  'env-toy-elf-moon-willow-a': '85426799429873',
  'env-toy-elf-moonbell-a': '125671025172348',
  'env-toy-elf-petal-litter-a': '80463843792668',
  'env-toy-elf-silver-grass-a': '93531981673986',
  'env-toy-elf-silver-grass-b': '132643968132868',
  'env-toy-elf-silver-reeds-a': '140423135066804',
  'env-toy-elf-silver-sapling-a': '115657264402724',
  'env-toy-elf-silverleaf-tree-a': '98789990278053',
  'env-toy-elf-silverleaf-tree-b': '107730962017952',
  'env-toy-elf-spirit-lily-a': '82620522859743',
  'env-toy-elf-starberry-bush-a': '126450030871312',
  'env-toy-elf-starberry-bush-b': '111978574541171',
  'env-toy-elf-starflower-a': '75111508065997',
  'env-toy-fern-a': '108099477484943',
  'env-toy-fern-b': '104422984735163',
  'env-toy-foxglove-a': '93390789037988',
  'env-toy-fruit-tree-a': '116583098691263',
  'env-toy-hazel-a': '133026740159167',
  'env-toy-hazel-b': '74937690252450',
  'env-toy-holly-a': '71258404560303',
  'env-toy-holly-b': '115352364684263',
  'env-toy-lavender-a': '124265620634362',
  'env-toy-leaf-litter-a': '113065586888588',
  'env-toy-leaf-litter-b': '125050742075266',
  'env-toy-lily-pads-a': '76481261323476',
  'env-toy-moss-patch-a': '91367354310692',
  'env-toy-poppy-a': '133943948800769',
  'env-toy-reeds-a': '135073839870093',
  'env-toy-rock-boulder-a': '81686797221258',
  'env-toy-rock-outcrop-a': '97100721619286',
  'env-toy-rock-standing-a': '92809241078546',
  'env-toy-rock-stepping-a': '82973277868611',
  'env-toy-sunflower-a': '136483637602157',
  'env-toy-tall-grass-a': '95382416520857',
  'env-toy-wildmix-a': '91637030121706',
  'env-toy-wildmix-b': '92435161424957',
  'env-toy-willow-a': '92670139865077',
};
const read = f => JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
const exists = f => fs.existsSync(path.join(root, f));

test('batch A, B and C: spec, sidecar and source blend exist for every asset, and each generator lists exactly its ids', () => {
  const generated = Object.keys(batchGlb).filter(id => exists(`assets/specs/${id}.json`));
  assert.equal(generated.length, Object.keys(batchGlb).length, 'every id of the table has a spec');
  for (const [gen, table] of [[GENERATOR, batchA], [GENERATOR_B, batchB], [GENERATOR_C, batchC], [GENERATOR_D, batchD]]) {
    const owned = fs.readdirSync(path.join(root, 'assets/specs')).filter(f => f.endsWith('.json') && read(`assets/specs/${f}`).generator === gen).map(f => f.replace('.json', ''));
    assert.deepEqual(owned.sort(), Object.keys(table).sort(), `a spec generated by ${gen} is missing from the test table, or the other way round`);
  }
  for (const id of Object.keys(batchGlb)) {
    assert.ok(exists(`assets/catalog/models/${id}.json`), `${id}: sidecar`);
    assert.ok(exists(`assets/source/${id}.blend`), `${id}: source blend`);
  }
});

test('batch A: triangles within the per-asset cap, extent below the streaming limit, ground pivot, one mesh module', () => {
  for (const [id, [cap]] of Object.entries(batchAll)) {
    const spec = read(`assets/specs/${id}.json`);
    assert.equal(spec.id, id);
    assert.equal(spec.category, 'environment');
    assert.equal(spec.generator, generatorOf(id));
    assert.ok(/^studs/.test(spec.units) && spec.modules.length === 1, id);
    const tris = spec.modules[0].triangles;
    assert.ok(tris > 0 && tris <= Math.min(cap, spec.maxTriangles), `${id}: ${tris} triangles, cap ${cap}`);
    assert.ok(spec.dimensions.every(d => d > 0 && d < 64), `${id}: extent ${spec.dimensions}`);
    assert.ok(/^ground at the object centre/.test(spec.pivot), id);
    assert.ok(new RegExp(`uploaded 2026-12-28 \\(Roblox asset ${uploaded[id]}, Approved\\); not loaded or checked in Studio`).test(spec.textures.studioStatus), `${id}: studioStatus`);
    assert.ok(/Approved by moderation/.test(spec.approval) && spec.approval.includes(uploaded[id]) && /owner review of the look pending/.test(spec.approval) && !/not uploaded/.test(spec.approval), `${id}: approval`);
  }
});

test('batch A: sidecar is complete (summary, tags, placement), realm per table, the Roblox id of the upload record, review state is per asset data', () => {
  for (const [id, [, category]] of Object.entries(batchAll)) {
    const side = read(`assets/catalog/models/${id}.json`);
    assert.equal(side.id, id);
    assert.equal(side.category, category, id);
    assert.deepEqual(side.realms, [realmOf(id)], `${id}: realms`);
    assert.ok(typeof side.summary === 'string' && side.summary.length > 30, `${id}: summary`);
    assert.ok(side.tags.includes('toy') && side.tags.length >= 4, `${id}: tags`);
    assert.ok(side.placement && side.placement.ground && side.placement.goesWith.length >= 1, `${id}: placement`);
    assert.deepEqual(side.ids, [{type: 'Model', id: uploaded[id], state: 'current'}], `${id}: Roblox id`);
    assert.ok(new RegExp(`Uploaded 2026-12-28 with the owner's approval: Roblox asset ${uploaded[id]}, moderation Approved; not loaded or checked in Studio`).test(side.notes), `${id}: upload record`);
    assert.ok(!/not uploaded|Not uploaded/.test(side.notes) && /MeshPart\.Color = white/.test(side.notes) && /Anchored = true/.test(side.notes) && /Recommended collision by kind/.test(side.notes), `${id}: stale wording or missing set-up note`);
    const kc = /Recommended collision by kind[^:]*: (.*)\.$/.exec(side.notes)[1];
    const k = batchAll[id][2];
    if (k === 'tree') assert.ok(/mesh CanCollide false; invisible anchored collider Part/.test(kc), `${id}: tree collider`);
    if (k === 'rock') assert.ok(/^CanCollide true/.test(kc), `${id}: rock collider`);
    const dates = REVIEW_DATES.join('|');
    assert.ok(new RegExp(`not reviewed yet; owner review pending|reviewed by the implementing agent on (${dates}); owner review pending|Claude acceptance review, (${dates}); owner review pending`).test(side.notes), `${id}: review state`);
    assert.ok(!/owner (reviewed|approved)|approved by the owner/i.test(side.notes), `${id}: must not claim an owner review`);
    assert.ok(!/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no spec facts in sidecar notes`);
    for (const g of side.placement.goesWith) assert.ok(exists(`assets/catalog/models/${g}.json`), `${id}: goesWith ${g} is not a model`);
  }
});

test('batch A: trees keep a trunk-only collision proxy, rocks a hull or boxes, flowers and ground plants none', () => {
  for (const [id, [, , kind]] of Object.entries(batchAll)) {
    const c = read(`assets/specs/${id}.json`).collision;
    if (kind === 'tree') {
      assert.equal(c.proxies.length, 1, id);
      assert.equal(c.proxies[0].fidelity, 'Hull', id);
      assert.ok(/NOT collidable/.test(c.note), id);
      assert.ok(c.proxies[0].sizeStuds[0] < 6 && c.proxies[0].sizeStuds[2] >= 5, `${id}: trunk proxy ${c.proxies[0].sizeStuds}`);
    } else if (kind === 'rock') {
      assert.ok(c.proxies.length >= 1, id);
    } else {
      assert.deepEqual(c.proxies, [], id);
    }
  }
  const steps = read('assets/specs/env-toy-rock-stepping-a.json');
  assert.equal(steps.collision.proxies.length, 4);
  assert.ok(steps.dimensions[2] <= 0.8, 'stepping stones are walkable');
});

test('batch B: sizes follow the brief (wide low pine, tall slim pine, snow variants as big as their base, low flat ground cover, tall snow grass)', () => {
  const d = id => read(`assets/specs/${D}${id}.json`).dimensions;
  const tris = id => read(`assets/specs/${D}${id}.json`).modules[0].triangles;
  assert.ok(d('mountain-pine-a')[0] > d('mountain-pine-a')[2] * 0.8 && d('mountain-pine-a')[2] >= 20, 'pine A is wide and tall');
  assert.ok(d('mountain-pine-b')[2] > 2.5 * d('mountain-pine-b')[0] && d('mountain-pine-b')[2] > d('mountain-pine-a')[2], 'pine B is tall and slim');
  for (const base of ['mountain-pine-a', 'mountain-pine-b', 'alpine-willow-a', 'alpine-willow-b', 'frost-birch-a']) {
    const a = d(base), b = d(`${base}-snow`);
    assert.ok(b.every((v, i) => Math.abs(v - a[i]) < 1.0), `${base}: snow variant keeps the shape`);
    assert.ok(tris(`${base}-snow`) > tris(base), `${base}: the snow caps add geometry`);
  }
  assert.ok(d('alpine-willow-b')[0] > d('alpine-willow-a')[0] && d('alpine-willow-a')[2] < 6, 'willows are low');
  assert.ok(d('lichen-patch-a')[2] <= 0.8 && d('alpine-cushion-a')[2] <= 2.0 && d('pine-litter-a')[2] <= 1.2);
  assert.ok(d('snow-grass-a')[2] >= 4 && d('snow-grass-a')[2] > d('snow-grass-b')[2]);
  assert.ok(d('gentian-a')[2] >= 2 && d('edelweiss-a')[2] >= 2 && d('frost-fern-a')[2] >= 1.5);
});

test('batch B: generator guarded, additive toy_common, ids carry the dwarf prefix and every old batch B id is mapped', () => {
  const src = fs.readFileSync(path.join(root, GENERATOR_B), 'utf8');
  assert.ok(/^if __name__ == "__main__":\n    run_main\(ASSETS, GENERATOR, REALMS\)/m.test(src));
  assert.ok(!/^run_main\(/m.test(src));
  for (const id of Object.keys(batchB)) assert.ok(id.startsWith('env-toy-dwarf-'), id);
  const rows = fs.readFileSync(path.join(root, 'docs/TOY-VEGETATION-REPLACEMENTS.md'), 'utf8').split('\n');
  assert.ok(!rows.some(l => /^\| env-veg-/.test(l) && /not yet \(batch B/.test(l)), 'no old row is left on batch B');
  const mapped = rows.filter(l => /^\| env-veg-/.test(l) && Object.keys(batchB).some(id => l.includes(`\`${id}\``))).length;
  assert.equal(mapped, 20 - 0, 'twenty old dwarf rows point to a batch B asset');
});

test('batch C: sizes follow the brief (tall slender tree, wide willow, low ground cover, flat litter) and every summary states the built size', () => {
  const d = id => read(`assets/specs/${E}${id}.json`).dimensions;
  assert.ok(d('silverleaf-tree-a')[2] >= 30 && d('silverleaf-tree-a')[0] >= 25, 'tree A is round and big');
  assert.ok(d('silverleaf-tree-b')[2] > 2.2 * d('silverleaf-tree-b')[0] && d('silverleaf-tree-b')[2] > d('silverleaf-tree-a')[2], 'tree B is slender and taller');
  assert.ok(d('silver-sapling-a')[2] < d('silverleaf-tree-a')[2] / 2);
  assert.ok(d('moon-willow-a')[0] > d('moon-willow-a')[2], 'the willow is wider than tall');
  assert.ok(d('lumen-blossom-tree-a')[0] > d('lumen-blossom-tree-a')[2], 'the blossom crown is wide');
  assert.ok(d('glow-moss-a')[2] <= 0.8 && d('moon-lily-pads-a')[2] <= 1.0 && d('petal-litter-a')[2] <= 0.3 && d('glow-fern-a')[2] >= 1.2);
  assert.ok(d('silver-grass-b')[2] > d('silver-grass-a')[2] && d('silver-reeds-a')[2] >= 9 && d('spirit-lily-a')[2] >= 4);
  for (const id of Object.keys(batchC)) {                                // summary numbers must be the built numbers, not the old ones
    const dims = read(`assets/specs/${id}.json`).dimensions, summary = read(`assets/catalog/models/${id}.json`).summary;
    const claimed = [...summary.matchAll(/(?:about |, | and |x )(\d+(?:\.\d+)?)(?= studs| x | wide| tall| high)/g)].map(m => Number(m[1]));
    assert.ok(claimed.length >= 1, `${id}: the summary states a size`);
    for (const n of claimed) assert.ok(dims.some(v => Math.abs(v - n) <= 0.6), `${id}: summary says ${n}, built ${dims}`);
    assert.ok(!/\b(emits?|emission|lit\b|lights?\b|shines?|illuminat)/i.test(summary), `${id}: the material has no emission, never claim light`);
  }
});

test('batch C: generator guarded, ids carry the elf prefix, every old batch C id is mapped, tree proxies match the trunk', () => {
  const src = fs.readFileSync(path.join(root, GENERATOR_C), 'utf8');
  assert.ok(/^if __name__ == "__main__":\n    run_main\(ASSETS, GENERATOR, REALMS\)/m.test(src));
  assert.ok(!/^run_main\(/m.test(src));
  assert.ok(!/emission/i.test(src.replace(/the one white material has no emission/i, '')), 'no emission anywhere in the generator');
  for (const id of Object.keys(batchC)) assert.ok(id.startsWith('env-toy-elf-'), id);
  const rows = fs.readFileSync(path.join(root, 'docs/TOY-VEGETATION-REPLACEMENTS.md'), 'utf8').split('\n');
  assert.ok(!rows.some(l => /^\| env-veg-/.test(l) && /not yet \(batch C/.test(l)), 'no old row is left on batch C');
  const mapped = rows.filter(l => /^\| env-veg-/.test(l) && Object.keys(batchC).some(id => l.includes(`\`${id}\``))).length;
  assert.equal(mapped, 18, 'eighteen old elf rows point to a batch C asset');
  for (const [id, [, , kind]] of Object.entries(batchC)) if (kind === 'tree') {                // visible trunk widths measured in the generator check: 4.4, 3.4, 1.9, 3.6, 5.3
    const spec = read(`assets/specs/${id}.json`), [w, , h] = spec.collision.proxies[0].sizeStuds;
    assert.ok(w >= 1.8 && w <= 5.4 && h >= 6, `${id}: trunk proxy ${w} x ${h}`);
    assert.ok(w < spec.dimensions[0] / 2, `${id}: the proxy is the trunk, not the crown`);
  }
});

test('batch A: sizes follow the brief (willow wider than tall, birch tall and slim, flat litter and moss, lily pads at water level, tall sunflower)', () => {
  const d = id => read(`assets/specs/${id}.json`).dimensions;
  assert.ok(d('env-toy-birch-a')[2] > 2.5 * d('env-toy-birch-a')[0], 'birch A is tall and slim');
  assert.ok(d('env-toy-birch-a')[2] > d('env-toy-birch-b')[2] && d('env-toy-birch-b')[2] > d('env-toy-birch-small-a')[2]);
  assert.ok(d('env-toy-willow-a')[0] > d('env-toy-willow-a')[2], 'willow is wider than tall');
  assert.ok(d('env-toy-leaf-litter-a')[2] <= 0.3 && d('env-toy-leaf-litter-b')[2] <= 0.3);
  assert.ok(d('env-toy-moss-patch-a')[2] <= 1.0);
  assert.ok(d('env-toy-lily-pads-a')[2] <= 1.0);
  assert.ok(d('env-toy-sunflower-a')[2] >= 6 && d('env-toy-foxglove-a')[2] >= 6);
  assert.ok(d('env-toy-reeds-a')[2] >= 8 && d('env-toy-cattails-a')[2] >= 7);
  assert.ok(d('env-toy-rock-standing-a')[2] > d('env-toy-rock-standing-a')[0], 'a standing stone stands');
});

test('generator: main is guarded and the shared module is only extended additively (no top-level call)', () => {
  const src = fs.readFileSync(path.join(root, GENERATOR), 'utf8');
  assert.ok(/^if __name__ == "__main__":\n    run_main\(ASSETS, GENERATOR, REALMS\)/m.test(src));
  assert.ok(!/^run_main\(/m.test(src));
  assert.ok(/--only/.test(fs.readFileSync(path.join(root, 'tools/gen/toy_common.py'), 'utf8')), 'toy_common keeps --only');
});

// ---------------------------------------------------------------- exported GLBs (git-ignored: run `assets prepare <id>` first)
function loadGlb(id) {
  const f = path.join(root, 'assets', 'export', `${id}.glb`);
  if (!fs.existsSync(f)) return null;
  const b = fs.readFileSync(f), n = b.readUInt32LE(12), g = JSON.parse(b.toString('utf8', 20, 20 + n));
  return {g, bin: b.subarray(20 + n + 8)};
}
function accessor({g, bin}, i) {
  const a = g.accessors[i], v = g.bufferViews[a.bufferView], off = (v.byteOffset ?? 0) + (a.byteOffset ?? 0);
  const comps = {SCALAR: 1, VEC3: 3, VEC4: 4}[a.type], T = {5121: Uint8Array, 5126: Float32Array, 5123: Uint16Array, 5125: Uint32Array}[a.componentType];
  const copy = bin.buffer.slice(bin.byteOffset + off, bin.byteOffset + off + a.count * comps * T.BYTES_PER_ELEMENT);
  return Array.from(new T(copy));
}

test('exported GLBs: one mesh, COLOR_0, triangle count equals the spec, consistent winding (no inverted face)', t => {
  const absent = Object.keys(batchGlb).filter(id => !loadGlb(id));
  for (const id of Object.keys(batchGlb)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    assert.equal(glb.g.meshes.length, 1, id);
    const prims = glb.g.meshes[0].primitives;
    for (const p of prims) assert.ok('COLOR_0' in p.attributes, `${id} lacks COLOR_0`);
    const tris = prims.reduce((s, p) => s + glb.g.accessors[p.indices].count / 3, 0);
    assert.equal(tris, read(`assets/specs/${id}.json`).modules[0].triangles, id);
    const pos = accessor(glb, prims[0].attributes.POSITION), idx = accessor(glb, prims[0].indices);
    const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(',');
    const edges = new Map();
    for (let k = 0; k < idx.length; k += 3) for (let e = 0; e < 3; e++) {
      const a = key(idx[k + e]), b = key(idx[k + (e + 1) % 3]), u = a < b ? `${a}|${b}` : `${b}|${a}`;
      (edges.get(u) ?? edges.set(u, []).get(u)).push(a < b ? 1 : -1);
    }
    let shared = 0;
    for (const [u, dirs] of edges) if (dirs.length === 2) { shared++; assert.equal(dirs[0] + dirs[1], 0, `${id}: edge ${u} traversed in the same direction twice (inverted face)`); }
    assert.ok(shared >= 20, `${id}: only ${shared} shared edges`);
  }
  if (absent.length) t.skip(`exports missing (run assets prepare): ${absent.join(', ')}`);
});

test('exported GLBs of batch C and D1: nothing sinks more than 0.05 studs below the ground pivot', t => {
  const absent = Object.keys({...batchC, ...batchD}).filter(id => !loadGlb(id));
  for (const id of Object.keys({...batchC, ...batchD})) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION);
    let minY = 1e9;
    for (let i = 1; i < pos.length; i += 3) minY = Math.min(minY, pos[i]);        // glTF y is up
    assert.ok(minY >= -0.05, `${id}: lowest point ${minY}`);
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

// ---------------------------------------------------------------- mapping doc
const doc = fs.readFileSync(path.join(root, 'docs/TOY-VEGETATION-REPLACEMENTS.md'), 'utf8');
const count = (text, id) => (text.match(new RegExp(`(?<![a-z0-9-])${id}(?![a-z0-9-])`, 'g')) ?? []).length;

test('replacement doc: every old env-veg id of the catalogue appears exactly once, and no unknown one', () => {
  const dir = path.join(root, 'assets/catalog/models');
  const old = fs.readdirSync(dir).map(f => f.replace('.json', '')).filter(i => i.startsWith('env-veg-'));
  assert.ok(old.length > 150, 'catalogue has the old vegetation');
  for (const id of old) assert.equal(count(doc, id), 1, `${id} must be listed exactly once`);
  const mentioned = new Set(doc.match(/(?<![a-z0-9-])env-veg-[a-z0-9-]+/g));
  assert.deepEqual([...mentioned].filter(i => !old.includes(i)), [], 'ids that are not in the catalogue');
});

test('replacement doc: greenvale rocks a..g, bush and fern are listed exactly once', () => {
  for (const id of ['a', 'b', 'c', 'd', 'e', 'f', 'g'].map(c => `env-greenvale-rock-${c}`).concat(['env-greenvale-bush', 'env-greenvale-fern'])) assert.equal(count(doc, id), 1, id);
});

test('replacement doc: every row has a target, every named env-toy id has a spec, every batch A asset is used', () => {
  const rows = doc.split('\n').filter(l => /^\| env-(veg|greenvale)-/.test(l));
  assert.ok(rows.length >= 195);
  for (const row of rows) {
    const target = row.split('|')[2].trim();
    assert.ok(/^`env-toy-[a-z0-9-]+`$/.test(target) || /^owned elsewhere \(session\)/.test(target) || /^not yet \(batch [B-E] /.test(target), `bad target: ${row}`);
    if (target.startsWith('`')) assert.ok(exists(`assets/specs/${target.slice(1, -1)}.json`), `${row}: no spec`);
  }
  for (const id of new Set(doc.match(/env-toy-[a-z0-9-]+/g))) assert.ok(exists(`assets/specs/${id}.json`), `${id}: no spec`);
  for (const id of Object.keys(batchGlb)) assert.ok(count(doc, id) >= (id in batchD ? 1 : 2), `${id}: used by no replacement row`);
  assert.ok(/\| env-veg-sapling-oak \| `env-toy-oak-small-a` \|/.test(doc));
  assert.ok(/owned elsewhere/.test(doc.split('\n').find(l => l.startsWith('| env-veg-dead-tree-a'))));
});

// ---------------------------------------------------------------- attachment
// Split the mesh into vertex-connected solids (glTF vertices are shared per corner only inside one solid, so welding by position is used);
// every solid must be linked through bounding boxes that touch (tolerance 0.03 studs) to a solid standing on the ground (z <= 0.03). Nothing floats.
function solids(glb) {
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION), idx = accessor(glb, pr.indices);
  const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(','), parent = new Map();
  const find = k => { while (parent.get(k) !== k) { parent.set(k, parent.get(parent.get(k))); k = parent.get(k); } return k; };
  for (const i of idx) if (!parent.has(key(i))) parent.set(key(i), key(i));
  for (let k = 0; k < idx.length; k += 3) for (const e of [1, 2]) parent.set(find(key(idx[k])), find(key(idx[k + e])));
  const boxes = new Map();
  for (const i of new Set(idx)) {
    const r = find(key(i)), b = boxes.get(r) ?? boxes.set(r, {lo: [1e9, 1e9, 1e9], hi: [-1e9, -1e9, -1e9]}).get(r);
    for (let c = 0; c < 3; c++) { const v = pos[i * 3 + c]; b.lo[c] = Math.min(b.lo[c], v); b.hi[c] = Math.max(b.hi[c], v); }
  }
  return [...boxes.values()].map(b => ({lo: [b.lo[0], -b.hi[2], b.lo[1]], hi: [b.hi[0], -b.lo[2], b.hi[1]]}));   // Blender frame (z up)
}

test('attachment: every solid of every asset of batches A to D1 touches the ground or a solid that does (nothing floats)', t => {
  const tol = 0.03, absent = Object.keys(batchGlb).filter(id => !loadGlb(id));
  for (const id of Object.keys(batchGlb)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const ps = solids(glb);
    assert.ok(ps.length >= 1, id);
    const touch = (a, b) => [0, 1, 2].every(c => a.lo[c] <= b.hi[c] + tol && b.lo[c] <= a.hi[c] + tol);
    const seen = new Set(ps.map((p, i) => i).filter(i => ps[i].lo[2] <= tol)), queue = [...seen];
    assert.ok(seen.size >= 1, `${id}: nothing reaches the ground`);
    while (queue.length) { const a = queue.pop(); ps.forEach((p, i) => { if (!seen.has(i) && touch(ps[a], p)) { seen.add(i); queue.push(i); } }); }
    const floating = ps.map((p, i) => i).filter(i => !seen.has(i));
    assert.equal(floating.length, 0, `${id}: ${floating.length} of ${ps.length} solids float, e.g. box ${JSON.stringify(floating.length ? ps[floating[0]] : null, (k, v) => typeof v === 'number' ? +v.toFixed(2) : v)}`);
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

// ---------------------------------------------------------------- batch D1 (orc and burnt plants, not uploaded)
test('batch D1: 26 assets, spec within the cap, not uploaded, summary states the built size, notes keep the pre-upload remark', () => {
  assert.equal(Object.keys(batchD).length, 26);
  for (const [id, [cap]] of Object.entries(batchD)) {
    const spec = read(`assets/specs/${id}.json`);
    assert.equal(spec.generator, GENERATOR_D, id);
    const tris = spec.modules[0].triangles;
    assert.ok(tris > 0 && tris <= Math.min(cap, spec.maxTriangles), `${id}: ${tris} triangles, cap ${cap}`);
    assert.ok(spec.dimensions.every(d => d > 0 && d < 64), `${id}: extent ${spec.dimensions}`);
    assert.ok(/^ground at the object centre/.test(spec.pivot), id);
    assert.ok(/^not uploaded/.test(spec.textures.studioStatus) && /not uploaded/.test(spec.approval), `${id}: spec must say not uploaded`);
    assert.ok(/compare with the in-game design pictures before any upload/.test(spec.notes), `${id}: pre-upload remark`);
    const m = /about ([\d.]+) x ([\d.]+) studs and ([\d.]+) tall/.exec(spec.description);
    assert.ok(m, `${id}: summary names its size`);
    for (let i = 0; i < 3; i++) assert.ok(Math.abs(Number(m[i + 1]) - spec.dimensions[i]) <= 0.06, `${id}: summary size ${m[i + 1]} vs built ${spec.dimensions[i]} (axis ${i})`);
    assert.ok(!/\{|\}|undefined|NaN/.test(spec.description), `${id}: template left open`);
  }
});

test('batch D1: sidecar is complete, realm per table, ids empty, not reviewed, no upload claim', () => {
  for (const [id, [, kind, realm]] of Object.entries(batchD)) {
    const side = read(`assets/catalog/models/${id}.json`);
    assert.equal(side.id, id);
    assert.equal(side.category, 'vegetation', id);
    assert.deepEqual(side.realms, [realm], `${id}: realms`);
    assert.deepEqual(side.ids, [], `${id}: not uploaded, no Roblox id`);
    assert.ok(side.summary.length > 40 && side.tags.includes('toy') && side.tags.includes(realm) && side.tags.length >= 5, `${id}: summary and tags`);
    assert.ok(side.placement && side.placement.ground && side.placement.goesWith.length >= 1, `${id}: placement`);
    for (const g of side.placement.goesWith) assert.ok(exists(`assets/catalog/models/${g}.json`), `${id}: goesWith ${g} is not a model`);
    assert.ok(/Not uploaded, not imported, not verified in Studio\./.test(side.notes) && /not reviewed yet; owner review pending/.test(side.notes), `${id}: notes`);
    assert.ok(!/Uploaded 20|moderation Approved|owner (reviewed|approved)/i.test(side.notes), `${id}: must not claim upload or owner review`);
    assert.ok(!/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no spec facts in sidecar notes`);
    assert.equal(side.summary, read(`assets/specs/${id}.json`).description, `${id}: summary equals the spec description`);
  }
});

test('batch D1: only the thorn tree has a collision proxy, and its proxy is as wide as the visible trunk', () => {
  for (const [id, [, kind]] of Object.entries(batchD)) {
    const c = read(`assets/specs/${id}.json`).collision;
    if (kind !== 'tree') { assert.deepEqual(c.proxies, [], id); continue; }
    assert.equal(c.proxies.length, 1, id);
    const [w, d, h] = c.proxies[0].sizeStuds;
    assert.equal(c.proxies[0].fidelity, 'Hull', id);
    assert.ok(/NOT collidable/.test(c.note), id);
    assert.ok(w >= 4.0 && w <= 5.0 && d >= 4.0 && h >= 5, `${id}: trunk proxy ${w}x${d}x${h}`);     // the trunk is 4.6 studs wide at the ground (spec summary)
    assert.ok(/4\.6 studs wide at the ground/.test(read(`assets/specs/${id}.json`).description), id);
  }
});

test('batch D1: decoration counts of the summaries are real (thorns, spikes, pods, stars, embers appear in the build)', () => {
  const d = id => read(`assets/specs/${id}.json`).description;
  assert.ok(/ 13 pale bone spikes/.test(d(O + 'bone-thorns-a')));
  for (const [k, n] of [['a', 27], ['b', 33], ['c', 39]]) assert.ok(new RegExp(` ${n} bone thorns, `).test(d(O + `ember-thorn-${k}`)), `ember thorn ${k}: ${d(O + `ember-thorn-${k}`)}`);
  for (const [k, n] of [['a', 2], ['b', 3], ['c', 4]]) assert.ok(new RegExp(` ${n} orange flowers,`).test(d(O + `ember-thorn-${k}`)), `ember thorn ${k} flowers`);
  for (const id of Object.keys(batchD)) for (const m of d(id).matchAll(/(\d+) /g)) assert.ok(Number(m[1]) < 400, `${id}: odd count ${m[1]}`);
});

// ---------------------------------------------------------------- batch E (building growth, tools/gen/toy_veg_bldg.py, not uploaded)
// Own table: ids [], never part of batchAll or the Roblox-id loops. id: [triangle cap, realm, kind, wall climber]
// Convention of the old set (docs/VEGETATION-KIT.md): wall plane y = 0, growth toward -Y, strips along +X, 16-stud base with about 1 stud of spill, never mirrored; roof moss flat at z = 0.
const GENERATOR_E = 'tools/gen/toy_veg_bldg.py';
const BL = 'env-toy-bldg-';
const batchE = {
  [BL + 'moss-strip-a']: [650, 'human', 'strip', false], [BL + 'moss-strip-b']: [700, 'human', 'strip', true], [BL + 'grass-fringe-a']: [1000, 'human', 'strip', false],
  [BL + 'wall-weeds-a']: [1100, 'human', 'strip', false], [BL + 'shrub-row-a']: [700, 'human', 'row', false],
  [BL + 'roof-moss-a']: [500, 'human', 'roof', false], [BL + 'roof-moss-b']: [600, 'human', 'roof', false],
  [BL + 'moss-strip-elf-a']: [800, 'elf', 'strip', true], [BL + 'frost-moss-strip-a']: [800, 'dwarf', 'strip', true], [BL + 'ash-weeds-strip-a']: [1050, 'orc', 'strip', false],
};
const oldOfE = {
  'ash-weeds-strip': 'ash-weeds-strip-a', 'frost-moss-strip': 'frost-moss-strip-a', 'grass-fringe': 'grass-fringe-a', 'moss-strip-a': 'moss-strip-a', 'moss-strip-b': 'moss-strip-b',
  'moss-strip-elf': 'moss-strip-elf-a', 'roof-moss-a': 'roof-moss-a', 'roof-moss-b': 'roof-moss-b', 'shrub-row': 'shrub-row-a', 'wall-weeds': 'wall-weeds-a',
};

test('batch E: 10 assets, spec within the cap, wall or roof convention in pivot, front and role, not uploaded, summary states the built size', () => {
  assert.equal(Object.keys(batchE).length, 10);
  const owned = fs.readdirSync(path.join(root, 'assets/specs')).filter(f => f.endsWith('.json') && read(`assets/specs/${f}`).generator === GENERATOR_E).map(f => f.replace('.json', ''));
  assert.deepEqual(owned.sort(), Object.keys(batchE).sort(), 'a spec generated by the batch E generator is missing from the table, or the other way round');
  for (const [id, [cap, , kind]] of Object.entries(batchE)) {
    const spec = read(`assets/specs/${id}.json`);
    assert.ok(exists(`assets/source/${id}.blend`), `${id}: source blend`);
    const tris = spec.modules[0].triangles;
    assert.ok(tris > 0 && tris <= Math.min(cap, spec.maxTriangles), `${id}: ${tris} triangles, cap ${cap}`);
    assert.ok(spec.dimensions.every(d => d > 0 && d < 64), `${id}: extent ${spec.dimensions}`);
    assert.ok(/^ground at the object centre/.test(spec.pivot), id);
    if (kind === 'roof') {
      assert.ok(/flat at z = 0/.test(spec.front) && /tilt/.test(spec.front) && spec.modules[0].role === 'roof-patch', `${id}: roof convention`);
      assert.ok(spec.dimensions[2] <= 1.3 && spec.dimensions[0] >= 5.5, `${id}: flat patch ${spec.dimensions}`);
    } else {
      assert.ok(/wall plane is y = 0/.test(spec.front) && /toward -Y/.test(spec.front) && /along \+X/.test(spec.front) && /never mirror/.test(spec.front), `${id}: wall convention`);
      assert.ok(/y = 0 is the wall plane/.test(spec.pivot) && spec.modules[0].role === 'wall-strip', `${id}: wall pivot`);
      assert.ok(spec.dimensions[0] >= 16.5 && spec.dimensions[0] <= 17.6, `${id}: 16-stud base plus about 1 stud of spill, got ${spec.dimensions[0]}`);
    }
    assert.ok(/^not uploaded/.test(spec.textures.studioStatus) && /not uploaded/.test(spec.approval), `${id}: spec must say not uploaded`);
    const m = /about ([\d.]+) x ([\d.]+) studs and ([\d.]+) tall/.exec(spec.description);
    assert.ok(m, `${id}: summary names its size`);
    for (let i = 0; i < 3; i++) assert.ok(Math.abs(Number(m[i + 1]) - spec.dimensions[i]) <= 0.06, `${id}: summary size ${m[i + 1]} vs built ${spec.dimensions[i]} (axis ${i})`);
    assert.ok(!/\{|\}|undefined|NaN/.test(spec.description) && !/\b(emits?|emission|lit\b|lights?\b|shines?|illuminat|glow)/i.test(spec.description), `${id}: summary`);
    assert.deepEqual(spec.collision.proxies, [], `${id}: no collision`);
  }
});

test('batch E: sidecar is complete, realm per table, ids empty, not reviewed, no upload claim, summary equals the spec description', () => {
  for (const [id, [, realm]] of Object.entries(batchE)) {
    const side = read(`assets/catalog/models/${id}.json`);
    assert.equal(side.id, id);
    assert.equal(side.category, 'vegetation', id);
    assert.deepEqual(side.realms, [realm], `${id}: realms`);
    assert.deepEqual(side.ids, [], `${id}: not uploaded, no Roblox id`);
    assert.ok(side.summary.length > 40 && side.tags.includes('toy') && side.tags.includes('building-growth') && side.tags.includes(realm) && side.tags.length >= 5, `${id}: summary and tags`);
    assert.ok(side.placement && side.placement.ground && side.placement.goesWith.length >= 1, `${id}: placement`);
    for (const g of side.placement.goesWith) assert.ok(exists(`assets/catalog/models/${g}.json`), `${id}: goesWith ${g} is not a model`);
    assert.ok(/Not uploaded, not imported, not verified in Studio\./.test(side.notes) && /not reviewed yet; owner review pending/.test(side.notes), `${id}: notes`);
    assert.ok(!/Uploaded 20|moderation Approved|owner (reviewed|approved)/i.test(side.notes) && !/pivot|front -Y|authored in studs/i.test(side.notes), `${id}: no upload claim, no spec facts`);
    assert.equal(side.summary, read(`assets/specs/${id}.json`).description, `${id}: summary equals the spec description`);
  }
});

test('batch E: sizes follow the old set (climbers reach their heights, shrubs about one metre, flat roof patches, low foundation strips)', () => {
  const d = id => read(`assets/specs/${BL}${id}.json`).dimensions;
  assert.ok(d('moss-strip-b')[2] >= 4.4 && d('moss-strip-elf-a')[2] >= 3.4 && d('frost-moss-strip-a')[2] >= 2.8, 'climbing strips reach 1.3 m, 1 m and 0.8 m up the wall');
  assert.ok(d('moss-strip-a')[2] <= 2.0 && d('grass-fringe-a')[2] <= 2.5 && d('ash-weeds-strip-a')[2] <= 2.5, 'plain strips stay low');
  assert.ok(d('shrub-row-a')[2] >= 3.6 && d('shrub-row-a')[2] <= 6.0, 'shrubs about 1 to 1.5 m');
  assert.ok(d('roof-moss-b')[0] > d('roof-moss-a')[0] * 1.5 && d('roof-moss-a')[0] >= 5.5 && d('roof-moss-b')[0] >= 9, 'patch B is the larger one');
  assert.ok(d('ash-weeds-strip-a')[1] <= 4 && d('moss-strip-a')[1] >= 4.5);
});

test('batch E: generator guarded, no emission wording, toy_common overrides are additive and the mapping doc points every batch E old id to its asset', () => {
  const src = fs.readFileSync(path.join(root, GENERATOR_E), 'utf8');
  assert.ok(/^if __name__ == "__main__":\n    run_main\(ASSETS, GENERATOR, REALMS\)/m.test(src) && !/^run_main\(/m.test(src));
  assert.ok(!/emission/i.test(src), 'no emission anywhere in the generator');
  const common = fs.readFileSync(path.join(root, 'tools/gen/toy_common.py'), 'utf8');
  for (const key of ['pivot', 'front', 'module_role', 'module_note']) assert.ok(new RegExp(`cfg\\.get\\("${key}"`).test(common), `toy_common: cfg override ${key}`);
  const rows = doc.split('\n');
  assert.ok(!rows.some(l => /^\| env-veg-/.test(l) && /not yet \(batch E/.test(l)), 'no old row is left on batch E');
  for (const [old, neu] of Object.entries(oldOfE)) assert.ok(rows.includes(`| env-veg-bldg-${old} | \`env-toy-bldg-${neu}\` |`), `row of env-veg-bldg-${old}`);
  for (const id of Object.keys(batchE)) assert.equal(count(doc, id), 2, `${id}: once in its row, once in the batch E list`);
});

test('batch E: GLB is one mesh with COLOR_0, triangles equal the spec, no part sinks below 0.05, nothing passes the wall plane, every part reaches the front', t => {
  const absent = Object.keys(batchE).filter(id => !loadGlb(id));
  for (const [id, [, , kind]] of Object.entries(batchE)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    assert.equal(glb.g.meshes.length, 1, id);
    const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION);
    assert.ok('COLOR_0' in pr.attributes, `${id}: COLOR_0`);
    assert.equal(glb.g.accessors[pr.indices].count / 3, read(`assets/specs/${id}.json`).modules[0].triangles, id);
    let minY = 1e9;
    for (let i = 1; i < pos.length; i += 3) minY = Math.min(minY, pos[i]);
    assert.ok(minY >= -0.05, `${id}: lowest point ${minY}`);
    const ps = solids(glb);
    if (kind === 'roof') {
      assert.ok(minY >= -0.01 && ps.every(p => p.hi[2] <= 1.3), `${id}: roof moss lies flat at z = 0`);
      continue;
    }
    for (const p of ps) {
      assert.ok(p.hi[1] <= 0.03, `${id}: a part passes the wall plane (max y ${p.hi[1].toFixed(2)})`);
      assert.ok(p.lo[1] <= -0.2, `${id}: a part does not reach toward -Y (min y ${p.lo[1].toFixed(2)})`);
    }
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

// Real geometry for batch E: per solid its vertices and triangles (Blender frame, z up), point-to-triangle distance and a ray-cast inside test.
function meshesOf(glb) {
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION), idx = accessor(glb, pr.indices);
  const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(','), parent = new Map();
  const find = k => { while (parent.get(k) !== k) { parent.set(k, parent.get(parent.get(k))); k = parent.get(k); } return k; };
  for (const i of idx) if (!parent.has(key(i))) parent.set(key(i), key(i));
  for (let k = 0; k < idx.length; k += 3) for (const e of [1, 2]) parent.set(find(key(idx[k])), find(key(idx[k + e])));
  const P = i => [pos[i * 3], -pos[i * 3 + 2], pos[i * 3 + 1]], comps = new Map();
  for (let k = 0; k < idx.length; k += 3) {
    const r = find(key(idx[k])), c = comps.get(r) ?? comps.set(r, {tris: [], verts: new Map(), lo: [1e9, 1e9, 1e9], hi: [-1e9, -1e9, -1e9]}).get(r);
    const t = [P(idx[k]), P(idx[k + 1]), P(idx[k + 2])];
    c.tris.push(t);
    for (const v of t) { c.verts.set(v.join(','), v); for (let a = 0; a < 3; a++) { c.lo[a] = Math.min(c.lo[a], v[a]); c.hi[a] = Math.max(c.hi[a], v[a]); } }
  }
  return [...comps.values()].map(c => ({...c, verts: [...c.verts.values()]}));
}
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]], dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]];
function distPointTri(p, [a, b, c]) {                      // closest point on a triangle (Ericson), returns the distance
  const ab = sub(b, a), ac = sub(c, a), ap = sub(p, a), d1 = dot(ab, ap), d2 = dot(ac, ap);
  const at = (q) => Math.hypot(p[0] - q[0], p[1] - q[1], p[2] - q[2]);
  if (d1 <= 0 && d2 <= 0) return at(a);
  const bp = sub(p, b), d3 = dot(ab, bp), d4 = dot(ac, bp);
  if (d3 >= 0 && d4 <= d3) return at(b);
  const vc = d1 * d4 - d3 * d2;
  if (vc <= 0 && d1 >= 0 && d3 <= 0) { const v = d1 / (d1 - d3); return at([a[0] + ab[0] * v, a[1] + ab[1] * v, a[2] + ab[2] * v]); }
  const cp = sub(p, c), d5 = dot(ab, cp), d6 = dot(ac, cp);
  if (d6 >= 0 && d5 <= d6) return at(c);
  const vb = d5 * d2 - d1 * d6;
  if (vb <= 0 && d2 >= 0 && d6 <= 0) { const w = d2 / (d2 - d6); return at([a[0] + ac[0] * w, a[1] + ac[1] * w, a[2] + ac[2] * w]); }
  const va = d3 * d6 - d5 * d4;
  if (va <= 0 && d4 - d3 >= 0 && d5 - d6 >= 0) { const w = (d4 - d3) / ((d4 - d3) + (d5 - d6)); return at([b[0] + (c[0] - b[0]) * w, b[1] + (c[1] - b[1]) * w, b[2] + (c[2] - b[2]) * w]); }
  const den = 1 / (va + vb + vc), v = vb * den, w = vc * den;
  return at([a[0] + ab[0] * v + ac[0] * w, a[1] + ab[1] * v + ac[1] * w, a[2] + ab[2] * v + ac[2] * w]);
}
const RAY = (() => { const d = [1, 0.0137, 0.0291], l = Math.hypot(...d); return d.map(v => v / l); })();
function inside(p, tris) {                                 // odd number of ray hits (Moeller-Trumbore)
  let hits = 0;
  for (const [a, b, c] of tris) {
    const e1 = sub(b, a), e2 = sub(c, a), h = cross(RAY, e2), det = dot(e1, h);
    if (Math.abs(det) < 1e-12) continue;
    const f = 1 / det, s = sub(p, a), u = f * dot(s, h);
    if (u < 0 || u > 1) continue;
    const q = cross(s, e1), v = f * dot(RAY, q);
    if (v < 0 || u + v > 1) continue;
    if (f * dot(e2, q) > 1e-9) hits++;
  }
  return hits % 2 === 1;
}
const near = (a, b, tol) => [0, 1, 2].every(c => a.lo[c] <= b.hi[c] + tol && b.lo[c] <= a.hi[c] + tol);
function attached(A, B, tol) {                             // a vertex of one solid lies inside the other or within tol of its surface
  if (!near(A, B, tol)) return false;
  for (const [X, Y] of [[A, B], [B, A]]) for (const v of X.verts) if (inside(v, Y.tris) || Y.tris.some(t => distPointTri(v, t) <= tol)) return true;
  return false;
}

test('batch E attachment: seeds are solids on the ground (z <= 0.03) and, for wall climbers only, solids whose back face is in y = 0; roof moss uses z = 0 only; nothing floats', t => {
  const tol = 0.03, absent = Object.keys(batchE).filter(id => !loadGlb(id));
  for (const [id, [, , kind, climber]] of Object.entries(batchE)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const ps = meshesOf(glb);
    const wallBacked = ps.map((p, i) => i).filter(i => Math.abs(ps[i].hi[1]) <= tol);        // max y within tolerance of the wall plane, not merely crossing it
    const seen = new Set(ps.map((p, i) => i).filter(i => ps[i].lo[2] <= tol));
    assert.ok(seen.size >= 1, `${id}: nothing stands on the ground`);
    if (climber) {
      assert.ok(wallBacked.length >= 6, `${id}: a wall climber needs wall-backed solids, found ${wallBacked.length}`);
      wallBacked.forEach(i => seen.add(i));
    }
    const queue = [...seen];
    while (queue.length) { const a = queue.pop(); ps.forEach((p, i) => { if (!seen.has(i) && attached(ps[a], p, tol)) { seen.add(i); queue.push(i); } }); }       // real distance: vertices inside or on the other solid, not boxes
    const floating = ps.map((p, i) => i).filter(i => !seen.has(i));
    assert.equal(floating.length, 0, `${id}: ${floating.length} of ${ps.length} solids float, e.g. ${JSON.stringify(floating.length ? [ps[floating[0]].lo, ps[floating[0]].hi] : null, (k, v) => typeof v === 'number' ? +v.toFixed(2) : v)}`);
    if (kind === 'roof') assert.ok(ps.some(p => p.lo[2] <= tol) && ps.every(p => p.lo[2] >= -0.05), `${id}: roof moss rests on z = 0`);
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

test('batch E: counted decorations are visible (every counted blossom, cap, berry, flower, seed head and tuft is its own solid in front of the wall)', t => {
  const absent = Object.keys(batchE).filter(id => !loadGlb(id));
  const keys = {'moss-strip-elf-a': ['blossoms'], 'frost-moss-strip-a': ['caps'], 'shrub-row-a': ['berries'], 'wall-weeds-a': ['flowers', 'chips'], 'grass-fringe-a': ['heads'], 'ash-weeds-strip-a': ['heads']};
  for (const [short, ks] of Object.entries(keys)) {
    const id = BL + short, glb = loadGlb(id);
    if (!glb) continue;
    const text = read(`assets/specs/${id}.json`).description, ps = solids(glb);
    for (const k of ks) {
      const m = new RegExp(`(\\d+) [^,.;]*?${k === 'chips' ? 'stone footing chips' : k === 'heads' ? '(?:seed block|dead stalks with seed blocks)' : k === 'caps' ? 'white rime caps' : k === 'blossoms' ? 'pale blossoms' : k === 'berries' ? 'red berries' : 'white flowers'}`).exec(text);
      assert.ok(m, `${id}: summary counts ${k}: ${text}`);
      assert.ok(ps.length >= Number(m[1]), `${id}: ${m[1]} ${k} claimed but only ${ps.length} solids built`);
    }
    assert.ok(ps.filter(p => p.lo[1] < -0.5).length >= 5, `${id}: decorations stand in front of the wall`);
  }
  assert.ok(/\d+ grass tufts/.test(read(`assets/specs/${BL}moss-strip-a.json`).description));
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

test('batch E: no counted part is buried (every solid shows at least 15% of its upper and front surface outside all other solids) and the red berries equal the claimed count', t => {
  const absent = Object.keys(batchE).filter(id => !loadGlb(id));
  for (const [id, [, , kind]] of Object.entries(batchE)) {
    const glb = loadGlb(id);
    if (!glb) continue;
    const ps = meshesOf(glb);
    ps.forEach((S, si) => {
      let total = 0, open = 0;
      for (const t of S.tris) {
        const n = cross(sub(t[1], t[0]), sub(t[2], t[0])), area = Math.hypot(...n) / 2;
        if (area < 1e-9) continue;
        const nn = n.map(v => v / (2 * area));
        if (nn[2] < -0.7 || (kind !== 'roof' && nn[1] > 0.5)) continue;                 // undersides and the side against the wall do not count
        for (const wts of [[1 / 3, 1 / 3, 1 / 3], [0.7, 0.15, 0.15], [0.15, 0.7, 0.15], [0.15, 0.15, 0.7]]) {      // four samples per triangle, so slim exposed tips count
          total += area / 4;
          const q = [0, 1, 2].map(c => t[0][c] * wts[0] + t[1][c] * wts[1] + t[2][c] * wts[2] + nn[c] * 0.03);
          if (!ps.some((O, oi) => oi !== si && [0, 1, 2].every(c => q[c] >= O.lo[c] && q[c] <= O.hi[c]) && inside(q, O.tris))) open += area / 4;
        }
      }
      assert.ok(total === 0 || open >= 0.15 * total, `${id}: solid ${si} at ${S.lo.map(v => v.toFixed(2))} is buried (${(100 * open / total).toFixed(0)}% exposed)`);
    });
  }
  const side = id => read(`assets/specs/${id}.json`).description;
  const glb = loadGlb(BL + 'shrub-row-a');
  if (glb) {
    const pr = glb.g.meshes[0].primitives[0], a = glb.g.accessors[pr.attributes.COLOR_0], div = {5121: 255, 5123: 65535}[a.componentType] ?? 1;
    const col = accessor(glb, pr.attributes.COLOR_0), nc = a.type === 'VEC4' ? 4 : 3;
    const pos = accessor(glb, pr.attributes.POSITION), idx = accessor(glb, pr.indices);
    const red = new Set(), all = new Set();
    for (const i of idx) { const r = col[i * nc] / div, g = col[i * nc + 1] / div; all.add(i); if (r > 0.4 && g < 0.3 && r > 2.2 * g) red.add(i); }
    const solidsOf = meshesOf(glb);
    const berries = solidsOf.filter(S => { const mid = S.verts[0], hit = [...red].some(i => Math.abs(pos[i * 3] - mid[0]) < 1e-3 && Math.abs(-pos[i * 3 + 2] - mid[1]) < 1e-3 && Math.abs(pos[i * 3 + 1] - mid[2]) < 1e-3); return hit; }).length;
    const claimed = Number(/(\d+) red berries/.exec(side(BL + 'shrub-row-a'))[1]);
    assert.equal(berries, claimed, `shrub row: ${claimed} red berries claimed, ${berries} red solids built`);
  }
  if (absent.length) t.skip(`exports missing: ${absent.join(', ')}`);
});

// ---------------------------------------------------------------- toy trees (tools/gen/toy_trees.py): 30 assets, broadleaf and conifer, three sizes, five seasons; NOT uploaded
// Own table (not batchGlb / batchAll), runs against the prepared GLBs (assets/export, git-ignored) with zero skips: a missing export fails.
// id: [triangle cap, kind, size, season]
const GENERATOR_T = 'tools/gen/toy_trees.py';
const TREE_HEIGHT = {broadleaf: {small: 13, medium: 27, large: 38}, conifer: {small: 14, medium: 26, large: 45}};
const TREE_CAPS = {
  broadleaf: {summer: 1450, spring: 2300, autumn: 1450, snow: 2100, burnt: 1050},
  conifer: {summer: 300, spring: 700, autumn: 300, snow: 500, burnt: 750},
};
const SEASONS_T = ['summer', 'spring', 'autumn', 'snow', 'burnt'], SIZES_T = ['small', 'medium', 'large'];
const batchT = {};
for (const kind of ['broadleaf', 'conifer']) for (const size of SIZES_T) for (const season of SEASONS_T) {
  batchT[`env-toy-${kind}-${size}-${season}`] = [TREE_CAPS[kind][season], kind, size, season];
}
const treeIds = Object.keys(batchT);
const TREE_ASSET = {                                                       // uploaded 2026-12-29, moderation Approved (owner message); order: summer spring autumn snow burnt
  'broadleaf-small': [117646703447961, 118568242567718, 114425171866629, 118236776007518, 128374277707741],
  'broadleaf-medium': [92840385172876, 106163257698803, 73657250449639, 122096183260288, 123458378188426],
  'broadleaf-large': [109101832934232, 119843834202508, 138744011810306, 82497250608285, 117205901877070],
  'conifer-small': [129378339947176, 125127149288527, 80530226189041, 107197374636731, 104527902152663],
  'conifer-medium': [139392688595491, 84578152339192, 129399075695046, 78281215813676, 72352015421035],
  'conifer-large': [121777590513324, 83171990763864, 119742932762735, 123427803701903, 94699245236990],
};
for (const [kz, ids] of Object.entries(TREE_ASSET)) ids.forEach((a, i) => { TREE_ASSET[`env-toy-${kz}-${SEASONS_T[i]}`] = String(a); });
const treesAbsent = () => treeIds.filter(id => !loadGlb(id));            // assets/export is git-ignored: CI has no GLBs, GLB-dependent tree tests skip then
const SKIP_T = 'exports missing (assets/export is git-ignored), run assets prepare';
const num = (text, re) => Number((text.match(re) ?? [])[1]);

test('trees: 30 assets with spec, sidecar and source blend, ids spelled in full, generator guarded', () => {
  assert.equal(treeIds.length, 30);
  for (const id of treeIds) for (const f of [`assets/specs/${id}.json`, `assets/catalog/models/${id}.json`, `assets/source/${id}.blend`]) assert.ok(exists(f), f);
  const src = fs.readFileSync(path.join(root, GENERATOR_T), 'utf8');
  assert.ok(/^if __name__ == "__main__":\n    run_main\(ASSETS, GENERATOR, REALMS\)/m.test(src));
  assert.ok(!/^run_main\(/m.test(src));
  assert.ok(!/^import konzept|konzept_baeume|Anwender/.test(src), 'no import of the concept script, no personal path');
});

test('trees: spec within the explicit cap, extent below the streaming limit, ground pivot, one mesh module, sizes follow the brief, summary states the built numbers', () => {
  for (const [id, [cap, kind, size, season]] of Object.entries(batchT)) {
    const s = read(`assets/specs/${id}.json`);
    assert.equal(s.maxTriangles, cap, id);
    assert.equal(s.maxTrianglesPerMesh, cap, id);
    assert.ok(s.modules.length === 1 && s.modules[0].triangles <= cap && s.modules[0].triangles >= 200, `${id}: ${s.modules[0].triangles} triangles`);
    assert.ok(s.dimensions.every(v => v < 64), `${id}: extent ${s.dimensions}`);
    assert.ok(/^ground at the object centre/.test(s.pivot), id);
    assert.equal(s.generator, GENERATOR_T, id);
    const h = s.dimensions[2], t = TREE_HEIGHT[kind][size];
    assert.ok(Math.abs(h - t) / t <= 0.06, `${id}: height ${h} vs brief ${t}`);
    const m = s.description.match(/about (\d+\.\d) x (\d+\.\d) studs and (\d+\.\d) tall/);
    assert.ok(m, `${id}: summary lacks the built size`);
    s.dimensions.forEach((v, i) => assert.ok(Math.abs(v - Number(m[i + 1])) <= 0.06, `${id}: summary size ${m[i + 1]} vs built ${v}`));
    assert.ok(/radius|wide at the ground/.test(s.description) && !/glow|emissive|lights? source/i.test(s.description.replace(/no light/g, '')), id);
    assert.ok(s.description.includes(kind) && s.description.toLowerCase().includes(season), `${id}: summary names kind and season`);
  }
  for (const kind of ['broadleaf', 'conifer']) for (const season of SEASONS_T) {
    const hs = SIZES_T.map(z => read(`assets/specs/env-toy-${kind}-${z}-${season}.json`).dimensions[2]);
    assert.ok(hs[0] < hs[1] && hs[1] < hs[2], `${kind} ${season}: ${hs}`);
  }
});

test('trees: sidecar complete, Roblox id recorded, realms empty, not reviewed, truthful upload claim (uploaded, not placed, not checked in Studio), goesWith exists, summary equals the spec description', () => {
  for (const id of treeIds) {
    const c = read(`assets/catalog/models/${id}.json`), s = read(`assets/specs/${id}.json`);
    assert.equal(c.id, id);
    assert.equal(c.category, 'vegetation');
    assert.deepEqual(c.ids, [{type: 'Model', id: TREE_ASSET[id], state: 'current'}], id);
    assert.ok(new RegExp(`Roblox asset ${TREE_ASSET[id]}, moderation Approved`).test(c.notes) && new RegExp(TREE_ASSET[id]).test(s.approval) && new RegExp(TREE_ASSET[id]).test(JSON.stringify(s)), `${id}: spec records the id`);
    assert.ok(/not placed in a game place/.test(s.approval) && /owner review of the look pending/.test(s.approval) && /not checked in Studio/.test(JSON.stringify(s)) && !/not uploaded/i.test(JSON.stringify(s)), `${id}: spec status is truthful`);
    assert.ok(fs.readFileSync(path.join(root, 'assets/catalog/roblox-vegetation-asset-ids.md'), 'utf8').split('\n').includes(`| ${id} | ${TREE_ASSET[id]} | Approved | uploaded, not placed |`), `${id}: id table row`);
    assert.deepEqual(c.realms, [], id);
    assert.equal(c.summary, s.description, id);
    assert.ok(c.tags.includes('tree') && c.tags.includes('toy'), id);
    assert.equal(new Set(c.tags).size, c.tags.length, `${id}: duplicate tags ${c.tags}`);
    assert.ok(/Four-view renders .*not reviewed yet; owner review pending/.test(c.notes), id);
    assert.ok(/Uploaded 2026-12-29/.test(c.notes) && /not placed in a game place, not checked in Studio/.test(c.notes) && !/Not uploaded/.test(c.notes), id);
    assert.ok(c.placement.goesWith.length >= 2 && c.placement.goesWith.every(g => exists(`assets/specs/${g}.json`)), id);
  }
});

test('trees: one trunk box proxy per tree, identical across all five seasons of one size, as wide as the built trunk base, says NOT collidable', t => {
  const haveGlb = treesAbsent().length === 0;
  for (const kind of ['broadleaf', 'conifer']) for (const size of SIZES_T) {
    const proxies = SEASONS_T.map(season => {
      const c = read(`assets/specs/env-toy-${kind}-${size}-${season}.json`).collision;
      assert.equal(c.proxies.length, 1);
      assert.equal(c.proxies[0].fidelity, 'Box');
      assert.ok(/NOT collidable/.test(c.note));
      return c.proxies[0];
    });
    for (const px of proxies) assert.deepEqual(px, proxies[0], `${kind} ${size}: trunk proxies differ between seasons`);
    const foot = !haveGlb ? [] : SEASONS_T.map(season => {                                  // measured trunk base (everything on the ground) of every season's mesh
      const pos = accessor(loadGlb(`env-toy-${kind}-${size}-${season}`), loadGlb(`env-toy-${kind}-${size}-${season}`).g.meshes[0].primitives[0].attributes.POSITION);
      let lo = [1e9, 1e9], hi = [-1e9, -1e9];
      for (let i = 0; i < pos.length; i += 3) if (pos[i + 1] <= 0.02) { lo = [Math.min(lo[0], pos[i]), Math.min(lo[1], pos[i + 2])]; hi = [Math.max(hi[0], pos[i]), Math.max(hi[1], pos[i + 2])]; }
      return [hi[0] - lo[0], hi[1] - lo[1]];
    });
    foot.forEach((f, i) => assert.ok(Math.abs(f[0] - foot[0][0]) < 0.02 && Math.abs(f[1] - foot[0][1]) < 0.02, `${kind} ${size}: trunk base ${f} in ${SEASONS_T[i]} vs ${foot[0]} in summer`));
    const [w, d, h] = proxies[0].sizeStuds;
    assert.deepEqual(proxies[0].centerStuds, [0, 0, Math.round(h / 2 * 100) / 100]);
    if (haveGlb) {
      const glb = loadGlb(`env-toy-${kind}-${size}-summer`);
      const pos = accessor(glb, glb.g.meshes[0].primitives[0].attributes.POSITION);
      let lo = [1e9, 1e9], hi = [-1e9, -1e9];
      for (let i = 0; i < pos.length; i += 3) if (pos[i + 1] <= 0.02) { lo = [Math.min(lo[0], pos[i]), Math.min(lo[1], pos[i + 2])]; hi = [Math.max(hi[0], pos[i]), Math.max(hi[1], pos[i + 2])]; }
      const gw = hi[0] - lo[0], gd = hi[1] - lo[1];                      // footprint of everything resting on the ground (trunk base and, for broadleaf, the root blocks)
      if (kind === 'conifer') assert.ok(Math.abs(w - gw) < 0.06 && Math.abs(d - gd) < 0.06, `${size}: proxy ${w}x${d} vs trunk base ${gw}x${gd}`);
      else assert.ok(w <= gw && d <= gd && w >= 0.5 * gw && d >= 0.5 * gd, `${size}: proxy ${w}x${d} vs ground footprint ${gw}x${gd}`);
    }
    assert.ok(h >= 3 && h < TREE_HEIGHT[kind][size] * 0.5, `${kind} ${size}: proxy height ${h}`);
  }
  if (!haveGlb) t.skip(SKIP_T);
});

function triangles(glb) {
  const pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION), idx = accessor(glb, pr.indices);
  const P = i => [pos[i * 3], -pos[i * 3 + 2], pos[i * 3 + 1]], out = [];
  for (let k = 0; k < idx.length; k += 3) out.push([P(idx[k]), P(idx[k + 1]), P(idx[k + 2])]);
  return out;
}
function clipArea(A, B) {                                                  // intersection area of two convex 2D polygons (Sutherland-Hodgman)
  const area = P => P.reduce((s, p, i) => s + (p[0] * P[(i + 1) % P.length][1] - P[(i + 1) % P.length][0] * p[1]), 0) / 2;
  if (area(A) < 0) A = [...A].reverse();
  if (area(B) < 0) B = [...B].reverse();
  let out = A;
  for (let i = 0; i < B.length && out.length; i++) {
    const a = B[i], b = B[(i + 1) % B.length], inp = out;
    out = [];
    const side = q => (b[0] - a[0]) * (q[1] - a[1]) - (b[1] - a[1]) * (q[0] - a[0]);
    for (let k = 0; k < inp.length; k++) {
      const p1 = inp[k], p2 = inp[(k + 1) % inp.length], s1 = side(p1), s2 = side(p2);
      if (s1 >= 0) out.push(p1);
      if ((s1 >= 0) !== (s2 >= 0)) { const t = s1 / (s1 - s2); out.push([p1[0] + (p2[0] - p1[0]) * t, p1[1] + (p2[1] - p1[1]) * t]); }
    }
  }
  return out.length >= 3 ? Math.abs(area(out)) : 0;
}

test('trees GLB: one mesh, COLOR_0, triangles equal the spec and stay within the cap, nothing below the ground, a part rests on z = 0, winding consistent', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  for (const [id, [cap]] of Object.entries(batchT)) {
    const glb = loadGlb(id);
    assert.ok(glb, `${id}: no export, run "assets prepare ${id}"`);
    assert.equal(glb.g.meshes.length, 1, id);
    const pr = glb.g.meshes[0].primitives;
    assert.ok(pr.every(p => 'COLOR_0' in p.attributes), `${id} lacks COLOR_0`);
    const tris = pr.reduce((s, p) => s + glb.g.accessors[p.indices].count / 3, 0);
    assert.equal(tris, read(`assets/specs/${id}.json`).modules[0].triangles, id);
    assert.ok(tris <= cap, id);
    const pos = accessor(glb, pr[0].attributes.POSITION);
    let minY = 1e9;
    for (let i = 1; i < pos.length; i += 3) minY = Math.min(minY, pos[i]);
    assert.ok(minY >= -0.001 && minY <= 0.03, `${id}: lowest point ${minY}`);
    const idx = accessor(glb, pr[0].indices), key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(','), edges = new Map();
    for (let k = 0; k < idx.length; k += 3) for (let e = 0; e < 3; e++) {
      const a = key(idx[k + e]), b = key(idx[k + (e + 1) % 3]), u = a < b ? `${a}|${b}` : `${b}|${a}`;
      (edges.get(u) ?? edges.set(u, []).get(u)).push(a < b ? 1 : -1);
    }
    for (const [u, dirs] of edges) if (dirs.length === 2) assert.equal(dirs[0] + dirs[1], 0, `${id}: edge ${u} traversed in the same direction twice`);
  }
});

test('trees GLB: no two overlapping faces are coplanar (parallel normals closer than 0.04 studs)', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  for (const id of treeIds) {
    const glb = loadGlb(id);
    assert.ok(glb, `${id}: no export`);
    const ts = triangles(glb).map(t => {
      const n = cross(sub(t[1], t[0]), sub(t[2], t[0])), l = Math.hypot(...n);
      return l < 1e-9 ? null : {t, n: n.map(v => v / l), l};
    }).filter(Boolean).map(o => ({...o, d: dot(o.n, o.t[0])}));
    const bad = [];
    for (let i = 0; i < ts.length && bad.length < 3; i++) for (let j = i + 1; j < ts.length; j++) {
      const c = dot(ts[i].n, ts[j].n);
      if (Math.abs(c) < 0.9995 || Math.abs(ts[i].d - (c > 0 ? ts[j].d : -ts[j].d)) >= 0.04) continue;
      const u = sub(ts[i].t[1], ts[i].t[0]), ul = Math.hypot(...u), uu = u.map(v => v / ul), v = cross(ts[i].n, uu);
      const proj = t => t.map(q => [dot(q, uu), dot(q, v)]);
      if (clipArea(proj(ts[i].t), proj(ts[j].t)) > 1e-3) { bad.push([i, j]); break; }
    }
    assert.equal(bad.length, 0, `${id}: coplanar overlapping triangles ${JSON.stringify(bad)}`);
  }
});

test('trees GLB attachment: every solid touches the ground or a solid that does (real mesh distance: a vertex inside another solid or within 0.03 of it)', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  const tol = 0.03;
  for (const id of treeIds) {
    const glb = loadGlb(id);
    assert.ok(glb, `${id}: no export`);
    const ps = meshesOf(glb);
    const minSolids = id.includes('conifer-') && !id.endsWith('burnt') ? 7 : 20;           // a clean conifer is trunk + five tiers + apex = 7 solids (was 20 for all trees)
    assert.ok(ps.length >= minSolids, `${id}: only ${ps.length} solids`);
    const seen = new Set(ps.map((p, i) => i).filter(i => ps[i].lo[2] <= tol)), queue = [...seen];
    assert.ok(seen.size >= 1, `${id}: nothing stands on the ground`);
    while (queue.length) { const a = queue.pop(); ps.forEach((p, i) => { if (!seen.has(i) && attached(ps[a], p, tol)) { seen.add(i); queue.push(i); } }); }
    const floating = ps.map((p, i) => i).filter(i => !seen.has(i));
    assert.equal(floating.length, 0, `${id}: ${floating.length} of ${ps.length} solids float, e.g. ${JSON.stringify(floating.length ? [ps[floating[0]].lo, ps[floating[0]].hi] : null, (k, v) => typeof v === 'number' ? +v.toFixed(2) : v)}`);
  }
});

test('trees GLB: seasons of one size share the same crown within a small tolerance (extent within 6 percent, burnt narrower but still spreading)', () => {
  for (const kind of ['broadleaf', 'conifer']) for (const size of SIZES_T) {
    const d = SEASONS_T.map(s => read(`assets/specs/env-toy-${kind}-${size}-${s}.json`).dimensions);
    for (const s of d.slice(1, 4)) [0, 1, 2].forEach(a => assert.ok(Math.abs(s[a] - d[0][a]) / d[0][a] <= 0.06, `${kind} ${size}: axis ${a} ${s[a]} vs ${d[0][a]}`));
    assert.ok(d[4][0] >= 0.55 * d[0][0] && d[4][0] <= 1.02 * d[0][0], `${kind} ${size}: burnt width ${d[4][0]} vs ${d[0][0]}`);
  }
});

test('trees: conifer tiers end in seven-sided caps (five triangles each) at five or more levels', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  for (const size of SIZES_T) {
    const ts = triangles(loadGlb(`env-toy-conifer-${size}-summer`)), levels = new Map();
    for (const t of ts) {
      const n = cross(sub(t[1], t[0]), sub(t[2], t[0])), l = Math.hypot(...n);
      if (n[2] / l > 0.999) { const k = t[0][2].toFixed(2); levels.set(k, (levels.get(k) ?? 0) + 1); }
    }
    const heptagons = [...levels.values()].filter(v => v === 5).length;
    assert.ok(heptagons >= 5, `${size}: ${heptagons} heptagon caps`);
  }
});

test('trees: burnt trees are stronger than the concept (broken limbs, stubs, splintered tips, ember paint spots counted and present in the built mesh), no glow claim', t => {
  const ember = c => c[0] > 0.5 && c[1] < 0.75 * c[0] && c[2] < 0.3 * c[0];
  let skipped = false;
  for (const kind of ['broadleaf', 'conifer']) for (const size of SIZES_T) {
    const id = `env-toy-${kind}-${size}-burnt`, d = read(`assets/specs/${id}.json`).description;
    assert.ok(/paint spots \(colour only, no light\)/.test(d), id);
    assert.ok(/splintered/.test(d) && /broken/.test(d), id);
    const spl = num(d, /(\d+) splintered/), emb = num(d, /and (\d+) orange ember/);
    assert.ok(spl >= 20 && emb >= 8, `${id}: ${spl} splintered tips, ${emb} embers`);
    if (kind === 'broadleaf') assert.ok(num(d, /with (\d+) broken limbs/) >= 12 && num(d, /and (\d+) stubs/) >= 4 && num(d, /(\d+) small charred leaf remnants/) >= 3, id);
    else assert.ok(num(d, /of (\d+) surviving charred sector/) >= 15 && num(d, /(\d+) broken bare limbs/) >= 6, id);
    const glb = loadGlb(id);
    if (!glb) { skipped = true; continue; }                              // spec assertions above still ran
    const pr = glb.g.meshes[0].primitives[0], idx = accessor(glb, pr.indices), col = accessor(glb, pr.attributes.COLOR_0);
    const nc = glb.g.accessors[pr.attributes.COLOR_0].type === 'VEC4' ? 4 : 3;
    const emberVerts = new Set();
    for (const i of new Set(idx)) if (ember([col[i * nc], col[i * nc + 1], col[i * nc + 2]])) emberVerts.add(i);
    assert.ok(emberVerts.size >= emb * 8 * 0.9, `${id}: ${emberVerts.size} ember vertices for ${emb} spots`);
    const ps = meshesOf(glb);
    assert.ok(ps.length >= 40, `${id}: ${ps.length} solids, a burnt tree is built from many broken pieces`);
  }
  if (skipped) t.skip(SKIP_T);
});

test('trees: no other season claims embers, and the non-burnt summaries state real counts (lumps, blossoms, tiers) that appear in the mesh', t => {
  for (const kind of ['broadleaf', 'conifer']) for (const size of SIZES_T) {
    for (const season of ['summer', 'spring', 'autumn', 'snow']) {
      const d = read(`assets/specs/env-toy-${kind}-${size}-${season}.json`).description;
      assert.ok(!/ember/.test(d), `${kind} ${size} ${season}`);
    }
    const sp = read(`assets/specs/env-toy-${kind}-${size}-spring.json`).description;
    assert.ok(num(sp, /(\d+) (white and pink )?blossom/) >= (kind === 'broadleaf' ? 30 : 10), sp);
  }
  const b = read('assets/specs/env-toy-broadleaf-medium-summer.json').description;
  assert.equal(num(b, /(\d+) hexagonal/), 21);
  const c = read('assets/specs/env-toy-conifer-medium-summer.json').description;
  assert.equal(num(c, /(\d+) stacked seven-sided tiers/), 5);
  const g = loadGlb('env-toy-broadleaf-medium-summer');
  if (!g) return t.skip(SKIP_T);                                           // the spec-text assertions above ran
  const solidsSummer = meshesOf(g).length, lumps = 21;
  assert.ok(solidsSummer >= lumps + num(b, /(\d+) limbs/), `solids ${solidsSummer}`);        // was lumps + 13: hidden limbs are pruned now, so the claimed limb count is the measure
});

test('trees GLB: no counted part is buried (every solid shows at least 15% of its non-underside surface outside all other solids)', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  for (const id of treeIds) {
    const ps = meshesOf(loadGlb(id)), bad = [];
    ps.forEach((S, si) => {
      let total = 0, open = 0;
      for (const t of S.tris) {
        const n = cross(sub(t[1], t[0]), sub(t[2], t[0])), area = Math.hypot(...n) / 2;
        if (area < 1e-9) continue;
        const nn = n.map(v => v / (2 * area));
        if (nn[2] < -0.7) continue;                                                      // undersides do not count
        for (const wts of [[1 / 3, 1 / 3, 1 / 3], [0.7, 0.15, 0.15], [0.15, 0.7, 0.15], [0.15, 0.15, 0.7]]) {
          total += area / 4;
          const q = [0, 1, 2].map(c => t[0][c] * wts[0] + t[1][c] * wts[1] + t[2][c] * wts[2] + nn[c] * 0.03);
          if (!ps.some((O, oi) => oi !== si && [0, 1, 2].every(c => q[c] >= O.lo[c] && q[c] <= O.hi[c]) && inside(q, O.tris))) open += area / 4;
        }
      }
      if (total > 0 && open < 0.15 * total) bad.push(`${S.lo.map(v => v.toFixed(1))} ${(100 * open / total).toFixed(0)}%`);
    });
    assert.equal(bad.length, 0, `${id}: ${bad.length} of ${ps.length} solids buried: ${bad.slice(0, 6).join(' | ')}`);
  }
});

test('trees: no open (boundary) edges: every mesh edge is used by at least two faces, so no solid has an open underside (non-manifold edges where solids overlap are allowed)', t => {
  if (treesAbsent().length) return t.skip(SKIP_T);
  for (const id of treeIds) {
    const glb = loadGlb(id), pr = glb.g.meshes[0].primitives[0], pos = accessor(glb, pr.attributes.POSITION), idx = accessor(glb, pr.indices);
    const key = i => [0, 1, 2].map(c => pos[i * 3 + c].toFixed(3)).join(','), edges = new Map();
    for (let k = 0; k < idx.length; k += 3) for (let e = 0; e < 3; e++) {
      const a = key(idx[k + e]), b = key(idx[k + (e + 1) % 3]), u = a < b ? `${a}|${b}` : `${b}|${a}`;
      edges.set(u, (edges.get(u) ?? 0) + 1);
    }
    const open = [...edges.values()].filter(v => v === 1).length;
    assert.equal(open, 0, `${id}: ${open} boundary edges used by only one face, a solid is open`);
  }
});

test('trees: replacement doc lists all 30 ids written in full as the future replacement set, and the render script knows the set', () => {
  assert.ok(/## New tree set/.test(doc));
  const section = doc.slice(doc.indexOf('## New tree set'));
  for (const id of treeIds) assert.equal(count(section, id), 1, `${id}: once in the tree section`);
  assert.ok(/future replacement set/.test(section) && /uploaded on 2026-12-29/.test(section) && /not placed in a game place and not checked in Studio/.test(section) && !/not uploaded/i.test(section.split('\n')[0]));
  const render = fs.readFileSync(path.join(root, 'tools/gen/toy_nature_render.py'), 'utf8');
  assert.ok(/IDS_TREES/.test(render) && /uebersicht-trees\.png/.test(render));
});
