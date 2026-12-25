import assert from 'node:assert/strict';
import {createHash} from 'node:crypto';
import test from 'node:test';
import fs from 'node:fs';
import {compose, load, picksOf, select, signature, stats, wearFromDurability} from '../tools/human-compose.mjs';
import {MATERIAL_SLOTS, buildParts, meshFor, orcKit, orcPreset, renderParts} from '../tools/kit-parts.mjs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const data = load();
const parts = Object.fromEntries(buildParts(data).parts.map(p => [p.id, p]));
const full = p => createHash('sha256').update(JSON.stringify(p)).digest('hex');
const GOLDEN = ['ee444e528c99b5e6','e9d91c604e58a195','3946f14ffaa7b261'];
const hash = seed => createHash('sha256').update(JSON.stringify({...compose(seed, data), recipeVersion: undefined})).digest('hex').slice(0, 16);

test('same seed gives the same person, golden seeds', () => {
  assert.deepEqual([1, 7, 42].map(hash), GOLDEN);
  assert.equal(hash(7), hash(7));
});

test('1000 seeds: every piece exists for its family, rules and triangle limit hold', () => {
  const meshes = new Set(data.spec.meshes.map(m => m.name));
  const roles = new Set();
  for (let seed = 1; seed <= 1000; seed++) {
    const p = compose(seed, data);
    roles.add(p.role);
    // Fit is gated by the part metadata: each worn mesh belongs to a chosen part for this body type and head kind.
    const chosen = picksOf(p, data).picks.map(id => parts[id]).filter(Boolean);
    const fitted = new Set(chosen.flatMap(part => part.meshes)
      .filter(m => ['*', p.family].includes(m.bodyType) && ['*', p.headKind].includes(m.bodyStyle)).map(m => m.mesh));
    for (const name of [...p.swaps, ...p.addons]) {
      assert.ok(Number.isFinite(data.spec.triangles[name]), `seed ${seed}: unknown mesh ${name}`);
      assert.ok(fitted.has(name), `seed ${seed}: ${name} does not fit ${p.family}/${p.headKind}`);
      if (name.startsWith('People_')) assert.ok(meshes.has(name), `seed ${seed}: ${name} not in the people spec`);
      // Injury heads and limbs are meshes of the male body only.
      if (name.startsWith('Human_Head_')) assert.equal(p.headKind, 'man', `seed ${seed}: ${name}`);
      if (/^Human_.*(Peg|Stump|Hook)/.test(name)) assert.ok(['male', 'fat'].includes(p.family), `seed ${seed}: ${name}`);
      if (name.startsWith('People_Beard_')) assert.ok(['man', 'heavy-man'].includes(p.headKind), `seed ${seed}: beard`);
    }
    assert.equal(new Set(p.addons).size, p.addons.length, `seed ${seed}: piece twice`);
    assert.ok(p.triangles <= data.manifest.maxTriangles, `seed ${seed}: ${p.triangles} triangles`);
    if (p.slots.hat.endsWith('hood')) assert.equal(p.slots.hair, 'none');
    if (['floppy', 'headscarf'].includes(p.slots.hat)) {
      assert.match(p.slots.hair, /^under-/, `seed ${seed}: bald under ${p.slots.hat}`);
      assert.ok(p.addons.includes(`People_Hair_${p.slots.hair}`), `seed ${seed}: under-hat piece missing`);
    } else assert.doesNotMatch(p.slots.hair, /^under-/);
    if (p.slots.mask !== 'none') assert.equal(p.slots.beard, 'none');
    for (const mesh of Object.keys(p.dye)) assert.ok(p.addons.includes(mesh), `seed ${seed}: dye of ${mesh}`);
  }
  assert.deepEqual([...roles].sort(), Object.keys(data.manifest.roles).filter(r => data.manifest.roles[r].weight > 0).sort()); // weight-0 roles are picks-only: never drawn
});

test('hidden slots do not count as variety, and people rarely repeat', () => {
  const p = compose(1, data);
  const masked = {...p, slots: {...p.slots, mask: 'face-mask', face: 'plain'}};
  const covered = {...masked, slots: {...masked.slots, face: 'broken-nose'}};
  assert.equal(signature(covered).full, signature(masked).full);
  const s = stats(1000, data);
  assert.ok(s.repeatRate < 0.02, `repeat rate ${s.repeatRate}`);
  assert.ok(s.geometryRepeatRate < 0.05, `geometry repeat rate ${s.geometryRepeatRate}`);
});

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8').replace(/\r\n/g, '\n');

test('seeds 0..999 keep their recipes (sha256 per seed)', () => {
  const before = text('tests/fixtures/human-compose/seeds-0-999.sha256').trim().split('\n');
  assert.equal(before.length, 1000);
  before.forEach((expected, seed) => assert.equal(full(compose(seed, data)), expected, `seed ${seed}`));
});

test('slots draw from their own streams', () => {
  const manifest = structuredClone(data.manifest);
  manifest.skin.push('pale');
  manifest.hairColour.push('auburn');
  for (let seed = 0; seed < 300; seed++) {
    const a = compose(seed, data), b = compose(seed, {...data, manifest});
    assert.deepEqual([b.culture, b.body, b.slots, b.addons, b.dye], [a.culture, a.body, a.slots, a.addons, a.dye], `seed ${seed}`);
  }
});

test('worst case per culture and family stays within the triangle limit, culture pieces included', () => {
  const {manifest} = data;
  for (const [culture, {slots: group}] of Object.entries(manifest.cultureGroups)) {
    for (const [body, {headKind}] of Object.entries(manifest.bodies)) {
      const top = group?.top[0] ?? 'shirt';
      let picks = [`culture.${culture}`, `body.${body}`, 'skin.tan', 'hairColour.brown', 'face.plain',
        `top.${top}`, `hat.${group?.hat?.[0] ?? 'none'}`,
        ...(manifest.hat[group?.hat?.[0]]?.hidesHair ? [] : [`hair.${manifest.hairStyle[headKind].find(h => h !== 'none')}`]),
        `sleeves.${top}-${Object.keys(manifest.sleeves[top])[0]}`, `legwear.${group?.legwear[0] ?? 'trousers'}`,
        `footwear.${group?.footwear[0] ?? 'boots'}`, `belt.${group ? group.belt?.[0] ?? 'none' : 'rope'}`,
        ...['outer', 'overlay', 'legwraps'].map(s => `${s}.${group?.[s]?.[0] ?? 'none'}`)];
      let worst = select({picks}, data).triangles, tried = 0;
      // Greedy: per slot keep the rule-valid option with the most triangles; two rounds for dependent slots.
      const all = [...['top', 'legwear', 'footwear', 'injury', 'outer', 'arms', 'overlay', 'legwraps', 'hat', 'mask', 'belt', 'pouch']
        .map(s => [s, Object.keys(manifest[s])]), ['hair', manifest.hairStyle[headKind]], ['beard', manifest.beard[headKind]], ['face', manifest.face[headKind]]];
      for (const [slot, options] of [...all, ...all]) {
        for (const option of options) {
          const next = [...picks.filter(p => !p.startsWith(`${slot}.`)), `${slot}.${option}`];
          let made;
          try { made = select({picks: next}, data); } catch (error) {
            assert.doesNotMatch(error.message, /triangle limit/, next.join(' '));
            continue;
          }
          tried++;
          if (made.triangles > worst) { worst = made.triangles; picks = next; }
        }
      }
      assert.ok(tried > 20 && worst <= manifest.maxTriangles, `${culture}/${body}: ${worst}`);
      if (process.env.PRINT_WORST) console.log(culture, body, worst);
    }
  }
});

test('select rebuilds every composed person from its picks', () => {
  for (let seed = 0; seed < 1000; seed++) {
    const {seed: _seed, role: _role, id: _id, ...expected} = compose(seed, data);
    const {id: _selected, ...actual} = select(picksOf(compose(seed, data), data), data);
    assert.deepEqual(actual, expected, `seed ${seed}`);
  }
});

const BASE = ['body.reference', 'skin.tan', 'hairColour.brown', 'face.plain', 'hair.crop', 'beard.full',
  'top.shirt', 'sleeves.shirt-short', 'legwear.trousers', 'footwear.boots', 'belt.rope'];
const pickInstead = (...picks) => [...BASE.filter(p => !picks.some(q => q.split('.')[0] === p.split('.')[0])), ...picks];

test('select rejects what the rules do not allow', () => {
  assert.equal(select({picks: BASE}, data).slots.hat, 'none');
  assert.equal(select({picks: pickInstead('hat.floppy')}, data).slots.hair, 'under-crop');
  const rejects = (input, message) => assert.throws(() => select(input, data), message);
  rejects({picks: [...BASE, 'hat.crown']}, /not allowed/);
  rejects({picks: [...BASE, 'wings.big']}, /unknown part/);
  rejects({picks: [...BASE, 'top.tunic']}, /two picks/);
  rejects({picks: BASE.filter(p => !p.startsWith('top.'))}, /pick required for top/);
  rejects({picks: pickInstead('hat.hood')}, /ruled out/);
  rejects({picks: pickInstead('mask.face-mask')}, /ruled out/);
  rejects({picks: pickInstead('face.beard')}, /ruled out/);
  rejects({picks: pickInstead('outer.coat')}, /ruled out/);
  rejects({picks: pickInstead('top.tunic')}, /requires top\.shirt/);
  rejects({picks: pickInstead('outer.vest', 'top.tunic', 'sleeves.tunic-short')}, /not allowed/);
  rejects({picks: pickInstead('body.female')}, /not allowed/);
  rejects({picks: pickInstead('hair.under-crop')}, /not allowed/);
  rejects({picks: BASE, colours: {top: 'Gold'}}, /not allowed/);
  rejects({picks: BASE, colours: {belt: 'Rust'}}, /no recolour/);
  assert.throws(() => select({picks: BASE}, {...data, manifest: {...data.manifest, maxTriangles: 100}}), /triangle limit/);
});

test('tier and wear only via select; player wear is derived, not stored', () => {
  const made = select({picks: BASE, tier: {top: 'Epic'}, wear: {top: 0.25}}, data);
  assert.deepEqual([made.tier, made.wear], [{top: 'Epic'}, {top: 0.25}]);
  assert.deepEqual(select(picksOf(made, data), data).wear, {top: 0.25});
  const plain = compose(3, data);
  assert.equal(plain.tier ?? plain.wear, undefined);
  assert.throws(() => select({picks: BASE, tier: {top: 'Mythic'}}, data), /unknown rarity/);
  assert.throws(() => select({picks: BASE, tier: {hair: 'Rare'}}, data), /no tier/);
  assert.throws(() => select({picks: BASE, wear: {top: 2}}, data), /within/);
  assert.throws(() => select({picks: BASE, wear: {hat: 0.5}}, data), /no part/);
  assert.throws(() => select({picks: BASE, wear: {top: 0.5}, kind: 'player'}, data), /derived from durability/);
  assert.equal(wearFromDurability(30, 40), 0.25);
  assert.throws(() => wearFromDurability(1, 0), /invalid durability/);
});

test('parts file is current and referenced by the sidecar', () => {
  assert.equal(text(data.manifest.partsFile), renderParts(data), 'run node tools/human-compose.mjs parts');
  const sidecar = JSON.parse(text('assets/catalog/models/characters-human-people-v1.json'));
  assert.equal(sidecar.parts, data.manifest.partsFile);
  const file = 'characters-human-people-v1.json';
  assert.deepEqual(validateSidecar(sidecar, file), []);
  assert.match(validateSidecar({...sidecar, parts: 'assets/characters/none.parts.json'}, file).join(), /parts must name/);
});

test('parts: rarity names, item links, material slots and exclusions', () => {
  const rules = text('src/server/ItemRules.luau');
  const table = rules.slice(rules.indexOf('ItemRules.Rarities = {'), rules.indexOf(':: { Rarity }'));
  assert.deepEqual(Object.keys(data.manifest.rarities), [...table.matchAll(/name = "(\w+)"/g)].map(m => m[1]));
  const items = text('src/shared/Eldoria/ItemData.luau');
  const linked = Object.values(parts).filter(p => p.itemId);
  assert.deepEqual(linked.map(p => p.id).sort(), Object.keys(data.manifest.itemIds).sort());
  for (const p of linked) assert.match(items, new RegExp(`^\\t${p.itemId} = \\{`, 'm'), p.itemId);
  for (const p of Object.values(parts)) {
    assert.ok((p.materialSlots ?? []).every(s => MATERIAL_SLOTS.includes(s)), p.id);
    for (const id of p.requires) assert.ok(parts[id], `${p.id} requires unknown ${id}`);
  }
  assert.throws(() => buildParts({...data, manifest: {...data.manifest, materialSlots: {}}}), /unmapped material/);
  for (let seed = 0; seed < 1000; seed++) {
    const person = compose(seed, data);
    const worn = picksOf(person, data).picks.map(id => parts[id]).filter(Boolean);
    for (const p of worn) {
      for (const excluded of p.excludes) assert.ok(['none', 'outer', undefined].includes(person.slots[excluded.slice(5)]), `seed ${seed}: ${p.id} ${excluded}`);
    }
  }
});

test('the schema takes the orc kit: every recipe is a preset that resolves to its modules', () => {
  const spec = JSON.parse(text('assets/specs/characters-orc-variants-v1.json'));
  const kit = orcKit(spec);
  const orc = Object.fromEntries(kit.parts.map(p => [p.id, p]));
  assert.equal(kit.maxTriangles, 30000);
  assert.ok(kit.parts.every(p => !p.id.includes('~')));
  // No two modules may collapse onto one mesh ref.
  assert.equal(new Set(kit.parts.flatMap(p => p.meshes.map(m => m.mesh))).size, spec.modules.length);
  for (const recipe of spec.recipes) {
    const preset = orcPreset(spec, recipe);
    const meshes = preset.picks.map(({part, r15Part, mesh}) => meshFor(orc[part], r15Part, preset.bodyType, preset.bodyStyles[r15Part], mesh));
    assert.deepEqual(meshes.map(m => m?.mesh), recipe.moduleIds, recipe.id);
    assert.equal(meshes.reduce((sum, m) => sum + m.triangles, 0), recipe.triangles, recipe.id);
    assert.ok(recipe.triangles <= kit.maxTriangles && kit.skinTones.includes(preset.skinTone), recipe.id);
  }
});

test('exported rig data: every body type is scalable and every people mesh carries its joints', () => {
  const rig = JSON.parse(text('assets/specs/r15-reference-rig.json')).parts;
  const parts = Object.keys(rig).filter(p => p !== 'HumanoidRootPart').sort();
  assert.equal(parts.length, 15);
  const {spec, manifest} = data;
  for (const body of Object.keys(manifest.bodies)) {
    assert.deepEqual(Object.keys(spec.bodyTypes[body] ?? {}).sort(), parts, body);
    assert.ok(spec.hipHeightStuds[body] > 0, `${body}: hipHeightStuds`);
  }
  const meshes = spec.meshes.filter(m => m.name.startsWith('People_'));
  for (const m of meshes) {
    assert.deepEqual(Object.keys(m.rigAttachments).sort(), Object.keys(rig[m.r15Part].attachments).sort(), m.name);
  }
  const joints = [['LowerTorso', 'UpperTorso', 'Waist'], ['UpperTorso', 'Head', 'Neck'], ...['Left', 'Right'].flatMap(s => [
    ['UpperTorso', `${s}UpperArm`, `${s}Shoulder`], [`${s}UpperArm`, `${s}LowerArm`, `${s}Elbow`], [`${s}LowerArm`, `${s}Hand`, `${s}Wrist`],
    ['LowerTorso', `${s}UpperLeg`, `${s}Hip`], [`${s}UpperLeg`, `${s}LowerLeg`, `${s}Knee`], [`${s}LowerLeg`, `${s}Foot`, `${s}Ankle`]])];
  // Hands and feet are Human_ meshes of the body spec.
  const all = [...meshes, ...JSON.parse(text('assets/specs/characters-human-body-v1.json')).meshes];
  for (const [parent, child, joint] of joints) {
    for (const part of [parent, child]) {
      const found = all.filter(m => m.r15Part === part && m.rigAttachments);
      assert.ok(found.length, `${part}: no mesh with attachments`);
      for (const m of found.filter(m => m.name.startsWith('People_'))) assert.ok(m.rigAttachments[`${joint}RigAttachment`], `${m.name}: ${joint}`);
    }
  }
});

const STEEL = ['headgear.steel_helm', 'armour.steel_cuirass', 'pelvis.steel_fauld', 'pauldrons.steel_pauldrons',
  'bracers.steel_bracers', 'gloves.steel_gauntlets', 'kneeguards.steel_cuisses', 'shins.steel_greaves', 'footwear.steel_sabatons'];
const STEEL_SLOTS = STEEL.map(p => p.split('.')[0]).filter(s => s !== 'footwear');
// Shirt, trousers and sleeves under the steel; `beard` only for heads that can wear one.
const knight = (body, ...instead) => {
  const {headKind} = data.manifest.bodies[body];
  const base = [`body.${body}`, 'skin.tan', 'hairColour.brown', 'face.plain', 'top.shirt', 'sleeves.shirt-one-long',
    'legwear.trousers', 'belt.none', ...STEEL, ...headKind.endsWith('woman') ? [] : ['beard.full']];
  return [...base.filter(p => !instead.some(q => q.split('.')[0] === p.split('.')[0])), ...instead];
};

const HELMETS = Object.keys(data.manifest.headgear).filter(o => o !== 'none');

test('armour: every body type wears the full set with every helmet within the triangle limits, hair hidden', () => {
  assert.deepEqual(HELMETS, ['steel_helm', 'winged_helm', 'hoplite_helm', 'great_helm', 'kettle', 'officer', 'sallet', 'bascinet', 'barbute', 'dread', 'warlord']);
  const bodies = Object.keys(data.manifest.bodies);
  assert.equal(bodies.length, 13);
  const triangles = data.spec.triangles;
  assert.equal(data.manifest.maxTriangles, 36000); // project target for people; the orc kit keeps its own 30000
  const rejected = data.manifest.armour.steel_cuirass.rejects;
  for (const body of bodies) {
    const {headKind} = data.manifest.bodies[body];
    const beards = data.manifest.beard[headKind].filter(b => b !== 'none' && !rejected.includes(`beard.${b}`));
    for (const helmet of HELMETS) {
      const shown = beards.length && !data.manifest.headgear[helmet].hidesBeard;
      for (const beard of shown ? beards : ['none']) {
        const p = select({picks: knight(body, `headgear.${helmet}`, `beard.${beard}`)}, data);
        assert.ok(p.triangles <= data.manifest.maxTriangles, `${body}/${helmet}/${beard}: ${p.triangles}`);
        assert.deepEqual([p.slots.hair, p.slots.beard, p.slots.hat, p.slots.mask], ['none', beard, 'none', 'none'], body);
        assert.ok(!p.addons.some(n => n.startsWith('People_Hair_')), body);
        const steel = p.addons.filter(n => n.startsWith('People_Armour_'));
        assert.equal(steel.length, 15, body);
        const set = steel.reduce((sum, n) => sum + triangles[n], 0);
        assert.ok(set <= 16500, `${body}/${helmet}: armour ${set}`);
        for (const n of steel) assert.ok(triangles[n] <= (/_(Chest|Helm)_/.test(n) ? 3000 : 1500), `${n}: ${triangles[n]}`);
        if (process.env.PRINT_WORST) console.log(body, helmet, beard, p.triangles, set);
      }
    }
  }
});

test('armour: the look helmets are picked only, hide the hair and rule out hats, masks and what they cover', () => {
  const refused = (...picks) => assert.throws(() => select({picks: knight('reference', ...picks)}, data), /not allowed|ruled out/, picks.join(' '));
  for (const helmet of HELMETS.filter(h => h !== 'steel_helm')) {
    assert.equal(data.manifest.headgear[helmet].pickOnly, true);
    for (const pick of ['hair.crop', 'hat.hood', 'mask.face-mask']) refused(`headgear.${helmet}`, pick);
  }
  for (const closed of ['hoplite_helm', 'great_helm', 'sallet', 'bascinet', 'dread', 'warlord']) refused(`headgear.${closed}`, 'beard.full');
  for (const open of ['winged_helm', 'kettle', 'officer', 'barbute']) {
    assert.equal(select({picks: knight('reference', `headgear.${open}`, 'beard.full')}, data).slots.beard, 'full');
  }
});

test('armour: a headgear that hides the beard drops it, the open helm keeps it', () => {
  const open = select({picks: knight('reference')}, data);
  assert.equal(open.slots.beard, 'full');
  assert.ok(open.addons.includes('People_Beard_full'));
  const closed = structuredClone(data);
  closed.manifest.headgear.steel_helm.hidesBeard = true;
  const hidden = select({picks: knight('reference').filter(p => !p.startsWith('beard.'))}, closed);
  assert.equal(hidden.slots.beard, 'none');
  assert.ok(!hidden.addons.some(n => n.startsWith('People_Beard_')));
  assert.throws(() => select({picks: knight('reference')}, closed), /ruled out|not allowed/);
});

test('armour: the clothes under it default to the loadout colours', () => {
  const colourOf = (person, mesh) => Object.values(person.dye[mesh] ?? {})[0];
  const shirt = 'Bandit_Shirt_Torn_male', trousers = 'Bandit_Trousers_Hips_male';
  const made = select({picks: knight('reference')}, data);
  assert.deepEqual([colourOf(made, shirt), colourOf(made, trousers)], ['Bandit_Slate', 'Bandit_SlateDark']);
  const own = select({picks: knight('reference'), colours: {legwear: 'Soot'}}, data);
  assert.equal(colourOf(own, trousers), 'Bandit_Soot');
});

test('armour: seeded people carry no armour slot, picked armour rebuilds from its recipe', () => {
  for (let seed = 0; seed < 1000; seed++) {
    const p = compose(seed, data);
    for (const slot of STEEL_SLOTS) assert.ok(!(slot in p.slots), `seed ${seed}: ${slot}`);
    assert.notEqual(p.slots.footwear, 'steel_sabatons', `seed ${seed}`);
  }
  const {id: _id, ...made} = select({picks: knight('female')}, data);
  const {id: _again, ...again} = select(picksOf(made, data), data);
  assert.deepEqual(again, made);
  assert.ok(!('headgear' in select({picks: [...BASE, 'headgear.none']}, data).slots));
});

test('armour: the breastplate tapers to the waist in side view and does not jut out over the fauld', () => {
  // Measured on the first armour set (a bell with a lip); front-back depth of the lower rim over the chest's, and how
  // far the rim stands out beyond the fauld's top lame (studs).
  const before = {male: [1.176, 0.119], fat: [1.169, 0.095], female: [1.273, 0.14], 'heavy-man': [1.171, 0.092],
    'heavy-woman': [1.165, 0.137]};
  const {profile} = data.spec.fitQa.armour;
  assert.deepEqual(Object.keys(profile).sort(), Object.keys(before).sort());
  for (const [family, [ratio, overhang]] of Object.entries(before)) {
    assert.ok(profile[family].ratio <= ratio - 0.07, `${family}: rim/chest depth ${profile[family].ratio}`);
    assert.ok(profile[family].overhang <= overhang - 0.06, `${family}: rim overhang ${profile[family].overhang}`);
  }
});

test('armour: what would clip or does not fit is rejected', () => {
  const rejects = (picks, message = /not allowed|ruled out/) => assert.throws(() => select({picks}, data), message, picks.join(' '));
  for (const pick of ['hat.hood', 'hat.floppy', 'mask.face-mask', 'belt.rope', 'pouch.left', 'outer.vest', 'outer.coat',
    'arms.wraps', 'footwear.boots', 'footwear.wraps', 'hair.crop']) rejects(knight('reference', pick));
  rejects(knight('reference', 'top.tunic', 'sleeves.tunic-short'), /top\.tunic is not allowed/);
  rejects(knight('reference', 'injury.peg-leg'), /shins\.steel_greaves is not allowed/);
  rejects(knight('reference', 'injury.peg-leg').filter(p => !p.startsWith('shins.')), /footwear\.steel_sabatons is not allowed/);
  rejects(knight('reference', 'injury.hook-hand'), /gloves\.steel_gauntlets is not allowed/);
  // The same injuries are fine without the piece they replace.
  const without = (injury, ...slots) => knight('reference', `injury.${injury}`).filter(p => !slots.includes(p.split('.')[0]));
  assert.equal(select({picks: without('hook-hand', 'gloves')}, data).slots.injury, 'hook-hand');
  assert.equal(select({picks: without('peg-leg', 'shins', 'footwear').concat('footwear.shoes')}, data).slots.injury, 'peg-leg');
  rejects([...BASE, 'headgear.steel_crown'], /not allowed/);
  rejects(knight('female', 'culture.horsefolk'));
});

test('armour: a beard the cuirass rejects is refused with it and allowed without it', () => {
  const rejected = data.manifest.armour.steel_cuirass.rejects;
  assert.ok(rejected.includes('beard.long') && rejected.includes('beard.very-long'));
  for (const body of ['reference', 'heavy-man']) {
    for (const beard of rejected) {
      assert.throws(() => select({picks: knight(body, beard)}, data), /beard\.[\w-]+ is not allowed/, `${body} ${beard}`);
      const without = select({picks: knight(body, beard).filter(p => !p.startsWith('armour.'))}, data);
      assert.equal(`beard.${without.slots.beard}`, beard);
    }
  }
});

// The material rule of human_armour.py: only these, and steel over at least half of the outer area that is
// neither accent nor bone.
const ARMOUR_MATERIALS = ['Armour_Accent', 'Armour_Bone', 'Armour_Brass', 'Armour_Dark', 'Armour_Leather', 'Armour_Metal'];
const materialFlaws = (materials, share) => [
  ...materials.filter(m => !ARMOUR_MATERIALS.includes(m)).map(m => `${m} not allowed`),
  ...materials.includes('Armour_Metal') && share >= 0.5 ? [] : ['Armour_Metal not dominant'],
];

test('armour: parts are steel, plain or dyed only, with their exclusions', () => {
  for (const id of STEEL) {
    const part = parts[id];
    assert.ok(part.materialSlots.includes('metal') && part.materialSlots.every(m => ['leather', 'metal'].includes(m)), id);
    assert.deepEqual(part.tiers, ['Common', 'Uncommon'], id);
  }
  assert.ok(parts['headgear.steel_helm'].excludes.includes('slot:hair'));
  assert.ok(!parts['headgear.steel_helm'].excludes.includes('slot:beard'));
  assert.equal(select({picks: knight('reference'), tier: {armour: 'Uncommon'}}, data).tier.armour, 'Uncommon');
  assert.throws(() => select({picks: knight('reference'), tier: {armour: 'Rare'}}, data), /no tier/);
  const styled = style => new Set(Object.values(parts).filter(p => style ? p.style === style : p.style).flatMap(p => p.meshes.map(m => m.mesh)));
  const armour = data.spec.meshes.filter(m => m.name.startsWith('People_Armour_'));
  assert.deepEqual(armour.filter(m => !styled().has(m.name)), [], 'every armour mesh belongs to a style');
  const steel = armour.filter(m => styled('steel').has(m.name));
  assert.equal(steel.length, 90);
  const share = data.spec.fitQa.armour.metalShare;
  for (const m of steel) assert.deepEqual(materialFlaws(m.materials, share[m.name]), [], m.name);
  for (const m of steel) assert.ok(m.materials.length <= 6, m.name);
  const used = new Set(steel.flatMap(m => m.materials));
  assert.deepEqual(ARMOUR_MATERIALS.filter(m => !used.has(m)), [], 'every allowed armour material is used by some mesh');
  for (const m of ARMOUR_MATERIALS) assert.ok(data.manifest.materialSlots[m], m);
  // Red counter-cases: a foreign material, too little steel, no steel at all.
  assert.deepEqual(materialFlaws(['Armour_Metal', 'Steel'], 0.9), ['Steel not allowed']);
  assert.deepEqual(materialFlaws(['Armour_Brass', 'Armour_Metal'], 0.3), ['Armour_Metal not dominant']);
  assert.deepEqual(materialFlaws(['Armour_Leather'], undefined), ['Armour_Metal not dominant']);
});

// A second style, made of the steel meshes: a cuirass, a helm and sabatons of its own, on the male family only.
const withFakeStyle = () => {
  const copy = structuredClone(data);
  const m = copy.manifest;
  m.armourStyles.hide = {...m.armourStyles.steel, families: ['male']};
  m.armour.hide_coat = {...m.armour.steel_cuirass, style: 'hide'};
  m.headgear.hide_cap = {...m.headgear.steel_helm, style: 'hide'};
  m.footwear.hide_boots = {...m.footwear.steel_sabatons, style: 'hide'};
  return copy;
};
const HIDE = ['body.reference', 'skin.tan', 'hairColour.brown', 'face.plain', 'top.shirt', 'sleeves.shirt-one-long',
  'legwear.trousers', 'belt.none', 'beard.none'];

test('armour styles: one style per person, helmets and sabatons included; ordinary boots go with any', () => {
  const fake = withFakeStyle();
  const wear = (...picks) => select({picks: [...HIDE, ...picks]}, fake);
  for (const boots of ['footwear.hide_boots', 'footwear.boots']) wear('armour.hide_coat', 'headgear.hide_cap', boots);
  for (const boots of ['footwear.steel_sabatons', 'footwear.boots']) wear('armour.steel_cuirass', 'headgear.steel_helm', boots);
  for (const picks of [
    ['armour.hide_coat', 'headgear.steel_helm', 'footwear.boots'], ['armour.steel_cuirass', 'headgear.hide_cap', 'footwear.boots'],
    ['armour.hide_coat', 'pelvis.steel_fauld', 'footwear.boots'], ['headgear.hide_cap', 'pelvis.steel_fauld', 'footwear.boots'],
    ['armour.hide_coat', 'footwear.steel_sabatons'], ['armour.steel_cuirass', 'footwear.hide_boots'],
  ]) assert.throws(() => wear(...picks), /is not allowed here/, picks.join(' '));
});

test('armour styles: a style is limited to its families and an unknown style is an error', () => {
  const fake = withFakeStyle();
  // No steel picks here: with them the mixing rule would reject the coat before the family filter is asked.
  const coat = body => ({picks: [...HIDE.map(p => p.startsWith('body.') ? `body.${body}` : p), 'armour.hide_coat', 'footwear.boots']});
  select(coat('reference'), fake);
  for (const body of ['female', 'heavy-man']) {
    assert.throws(() => select(coat(body), fake), /armour\.hide_coat is not allowed/);
  }
  const built = Object.fromEntries(buildParts(fake).parts.map(p => [p.id, p]));
  assert.deepEqual(built['armour.hide_coat'].bodyFamily, ['male']);
  assert.equal(built['armour.hide_coat'].style, 'hide');
  assert.equal(built['armour.steel_cuirass'].bodyFamily.length, 5);
  assert.equal(built['footwear.steel_sabatons'].style, 'steel');
  assert.equal(built['footwear.boots'].style, undefined);
  fake.manifest.armour.hide_coat.style = 'silk';
  assert.throws(() => buildParts(fake), /unknown armour style silk/);
});

test('leather armour: pelvis.leather_pteruges goes with the leather cuirass, not with steel or on fat bodies', () => {
  const wear = (body, ...more) => [`body.${body}`, 'skin.tan', 'hairColour.brown', 'face.plain', 'top.shirt',
    'sleeves.shirt-one-long', 'legwear.trousers', 'footwear.boots', 'pelvis.leather_pteruges',
    `hair.${data.manifest.hairStyle[data.manifest.bodies[body].headKind].find(h => h !== 'none')}`, ...more];
  assert.equal(parts['pelvis.leather_pteruges'].style, 'leather');
  assert.deepEqual(parts['pelvis.leather_pteruges'].bodyFamily, ['male', 'female', 'heavy-man']);
  for (const body of ['reference', 'female', 'heavy-man']) select({picks: wear(body, 'armour.leather_cuirass')}, data);
  assert.throws(() => select({picks: wear('reference', 'armour.steel_cuirass')}, data), /is not allowed here/);
  for (const body of ['fat', 'heavy-woman']) {
    assert.throws(() => select({picks: wear(body)}, data), /pelvis\.leather_pteruges is not allowed/, body);
  }
});

test('leather armour: the cuirass fits three families, goes over the shirt alone and rejects the very long beard', () => {
  const wear = (body, ...more) => [...knight(body, ...more.filter(p => p.startsWith('beard.')))
    .filter(p => !p.includes('steel_') && !p.startsWith('footwear.')), 'armour.leather_cuirass', 'footwear.boots',
    `hair.${data.manifest.hairStyle[data.manifest.bodies[body].headKind].find(h => h !== 'none')}`,
    ...more.filter(p => !p.startsWith('beard.'))];
  assert.deepEqual(data.manifest.armourStyles.leather.families, ['male', 'female', 'heavy-man']);
  assert.deepEqual(parts['armour.leather_cuirass'].bodyFamily, ['male', 'female', 'heavy-man']);
  for (const body of ['reference', 'female', 'heavy-man']) select({picks: wear(body)}, data);
  for (const body of ['fat', 'heavy-woman']) {
    assert.throws(() => select({picks: wear(body)}, data), /armour\.leather_cuirass is not allowed/, body);
  }
  select({picks: wear('reference', 'beard.long')}, data);
  assert.throws(() => select({picks: wear('reference', 'beard.very-long')}, data), /beard\.very-long is not allowed/);
  for (const piece of ['headgear.steel_helm', 'pelvis.steel_fauld']) {
    assert.throws(() => select({picks: wear('reference', piece)}, data), /is not allowed here/, piece);
  }
});
