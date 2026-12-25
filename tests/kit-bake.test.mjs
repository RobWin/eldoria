import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {DEFAULT_LOOK, MAX_CHARACTERS, MAX_VARIANTS, OUTPUT, bake, hipHeight, humanMaterials, listVariants, load, mergeLists, render, variantKey} from '../tools/kit-bake.mjs';
import {compose, picksOf} from '../tools/human-compose.mjs';

const data = load();
const baked = bake(data);
const text = render(baked);
const close = (actual, expected, message, tolerance = 2e-3) => expected.forEach((v, i) => assert.ok(Math.abs(actual[i] - v) <= tolerance, `${message}: ${actual} is not ${expected}`));
const withPresets = (presets, over = {}) => ({...data, list: {heroes: {}, presets}, ...over});

// Reads the Luau subset the baker writes back, so the tests see the file and not the baker's own objects.
const parse = source => {
  const json = source.replace(/^--.*$/gm, '').replace('return', '').replace(/([{,\n])(\w+)=/g, '$1"$2":').replace(/,(\s*})/g, '$1');
  const stack = [];
  let out = '';
  for (let i = 0; i < json.length; i++) {
    if (json[i] === '"') { const end = json.indexOf('"', i + 1); out += json.slice(i, end + 1); i = end; continue; }
    if (json[i] === '{') { const object = /^\{\s*"\w+":/.test(json.slice(i, i + 60)); stack.push(object); out += object ? '{' : '['; continue; }
    if (json[i] === '}') { out += stack.pop() ? '}' : ']'; continue; }
    out += json[i];
  }
  return JSON.parse(out);
};
const file = parse(text);
const character = (race, id, from = file) => {
  const kit = from.races[race], preset = kit.presets.find(p => p.id === id);
  return {...preset, parts: Object.fromEntries(preset.parts.map(i => [kit.bases[i - 1].part, kit.bases[i - 1]])), layers: preset.layers.map(i => kit.layers[i - 1])};
};
const orcSpec = data.orc.spec;
const orcModule = id => orcSpec.modules.find(m => m.id === id);
const bakeOne = preset => {
  const one = parse(render(bake(withPresets([preset]))));
  return character(preset.race, preset.id, one);
};

const spec = data.human.spec, bodyTypes = Object.keys(data.human.manifest.bodies);
const dressed = (body, over) => ({id: 'x', race: 'human', role: 'commoner', picks: [`body.${body}`, 'skin.tan', 'hairColour.brown', 'face.plain', 'hat.hood', 'top.shirt', 'legwear.trousers', 'footwear.boots', 'belt.leather'], ...over});

test('data file is current, deterministic and small enough', () => {
  assert.equal(fs.readFileSync(new URL(`../${OUTPUT}`, import.meta.url), 'utf8').replace(/\r\n/g, '\n'), text, 'run node tools/kit-bake.mjs');
  assert.equal(render(bake(load())), text);
  assert.ok(text.length < MAX_CHARACTERS);
  for (const [race, {variants}] of Object.entries(baked.counts)) assert.ok(variants <= MAX_VARIANTS[race]);
  for (const [race, id] of Object.entries(data.list.heroes)) assert.equal(file.races[race].hero, id);
});

test('orc hook and peg: size, attachments and layer offsets come from the module boxes', () => {
  const hook = character('orc', 'orc-hook-raider'), scale = orcSpec.bodyTypes.lean.scalesByPart.RightHand;
  const box = orcModule('body.RightHand.hook');
  close(hook.parts.RightHand.size, [1.0595, 0.8849, 1.1309].map((v, i) => v * scale[i]), 'hook size');
  close(hook.parts.RightHand.attachments.RightWristRigAttachment, [0, 1, 2].map(i => ([0, 0.132, 0][i] - box.bboxCentreInPartStuds[i]) * scale[i]), 'hook wrist');
  assert.equal(hook.parts.RightHand.unsafe, 'injury swap');
  assert.equal(hook.parts.LeftHand.unsafe, undefined);

  const peg = character('orc', 'orc-peg-raider'); // body type normal: every scale is 1
  close(peg.parts.LeftFoot.size, [0.4339, 0.312, 0.4181], 'peg size');
  close(peg.parts.LeftFoot.attachments.LeftAnkleRigAttachment, [0, 0.106, -0.0229], 'peg ankle');
  assert.equal(peg.parts.LeftLowerLeg.unsafe, 'injury swap');
});

test('orc fat: layers are offset from the fat body module, not from the part centre', () => {
  const fat = character('orc', 'orc-fat-butcher'), scale = orcSpec.bodyTypes.fat.scalesByPart;
  const apron = fat.layers.find(l => l.key.startsWith('apron.UpperTorso'));
  close(apron.offset, [0.0013 * scale.UpperTorso[0], (0.0252 - 0.0055) * scale.UpperTorso[1], (-0.1757 + 0.1744) * scale.UpperTorso[2]], 'apron');
  close(fat.parts.UpperTorso.size, [2.2357, 1.709, 1.4786].map((v, i) => v * scale.UpperTorso[i]), 'fat torso');
});

test('human attachments use the pivot offsets, the centre of each mesh and the body scale', () => {
  const hero = character('human', 'human-hero'); // reference body
  close(hero.parts.LeftUpperArm.attachments.LeftShoulderRigAttachment, [0.05 + 0.0197, 0.39, -0.0029], 'shoulder');
  close(hero.parts.RightHand.attachments.RightGripAttachment, [-0.0031, -0.158 + 0.0837, 0.0294], 'grip');
  close(hero.parts.Head.attachments.HatAttachment, [0, (0.59 + 0.0445) * 0.9, -0.0052 * 0.9], 'hat');

  const peg = character('human', 'human-commoner-peg'), strong = data.body.bodyTypes.strong.scaleXYZ.RightFoot;
  close(peg.parts.RightFoot.size, [0.16, 0.306, 0.16].map((v, i) => v * strong[i]), 'peg size');
  close(peg.parts.RightFoot.attachments.RightAnkleRigAttachment, [0, 0.109 * strong[1], 0], 'peg ankle');

  const stump = character('human', 'human-thug-hook'), hook = stump.layers.find(l => l.key.startsWith('Human_Hook_Left'));
  close(stump.parts.LeftHand.attachments.LeftWristRigAttachment, [0, 0.132 - 0.0125, 0], 'stump wrist');
  close(hook.offset, [0, -0.3327 - 0.0125, -0.1112], 'hook offset');
  assert.equal(hook.slot, 'injury');

  const woman = character('human', 'human-commoner-woman'), torso = data.human.spec.bodyTypes.female.UpperTorso;
  close(woman.parts.UpperTorso.size, [1.8012, 1.91, 1.0748].map((v, i) => v * torso[i]), 'female torso is scaled too');

  const fat = character('human', 'human-thug-fat'), belly = fat.layers.find(l => l.key.startsWith('Human_Belly_Shell'));
  const wide = data.body.bodyTypes.fat.scaleXYZ.UpperTorso;
  close(belly.offset, [0, (-0.48 + 0.02) * wide[1], (-0.1476 + 0.022) * wide[2]], 'belly');
  assert.equal(belly.slot, 'body');
});

test('hip height: reference rig, and short, tall and huge bodies against the generator chain', () => {
  const rig = data.rig.parts;
  const plain = Object.fromEntries(Object.entries(rig).map(([p, {size, attachments}]) => [p, {size, attachments}]));
  assert.ok(Math.abs(hipHeight(plain) - data.rig.hipHeight) < 5e-3);
  for (const [recipe, type] of [['elder_orc', 'short'], ['hooded_scout', 'tall'], ['chieftain', 'huge']]) {
    // The part origins of the spec come from the chain of the generator: root joint down to the bottom of the foot box.
    const {partOriginsStuds: at, scaledAttachmentsStuds: joints, scaledSizesStuds: size} = orcSpec.bodyTypes[type];
    const expected = at.LowerTorso[1] + joints.LowerTorso.RootRigAttachment[1] - (at.LeftFoot[1] - size.LeftFoot[1] / 2);
    const {hipHeight: actual} = bakeOne({id: 'x', race: 'orc', role: 'x', recipe});
    assert.ok(Math.abs(actual - expected) < 4e-3, `${type}: ${actual} is not ${expected}`);
  }
  const leg = body => {
    const s = data.body.bodyTypes[body].scaleXYZ;
    return 0.92 * s.LeftUpperLeg[1] + 1.009 * s.LeftLowerLeg[1] + (0.106 + 0.156) * s.LeftFoot[1];
  };
  for (const [id, body] of [['human-commoner-short', 'short'], ['human-hero', 'reference']]) {
    assert.ok(Math.abs(character('human', id).hipHeight - leg(body)) < 1e-3, body);
  }
  assert.ok(Math.abs(bakeOne(dressed('tall')).hipHeight - leg('tall')) < 1e-3, 'tall');
});

test('palettes name materials: skin, hair, dye, recolour and painted skin', () => {
  const list = listVariants(baked);
  const of = (race, id, start) => {
    const c = character(race, id);
    return list[race][[...Object.values(c.parts), ...c.layers].find(x => x.key.startsWith(start)).key].materials;
  };
  assert.deepEqual(of('human', 'human-hero', 'People_Head_man'), {
    Human_Skin: 'Human_Skin_Tan', Human_EyeWhite: 'Human_EyeWhite', Human_Hair: 'Human_Hair_Brown', Human_Mouth: 'Human_Mouth', Human_Lip: 'Human_Lip', Human_Iris: 'Human_Iris'});
  assert.equal(of('human', 'human-hero', 'People_Hair_').Human_Hair, 'Human_Hair_Brown');
  assert.equal(of('human', 'human-thug-bearded', 'Bandit_Hair_Messy').Bandit_HairAsh, 'Human_Hair_Red');
  assert.equal(of('human', 'human-thug-bearded', 'Human_Head_Stubble').Human_Stubble, 'Human_Stubble_Tan');
  const dyed = bakeVariants({id: 'x', race: 'human', role: 'commoner', picks: data.list.presets[0].picks, colours: {top: 'Rust'}});
  const shirt = Object.entries(dyed).find(([k]) => k.startsWith('Bandit_Shirt_Torn'))[1].materials;
  assert.equal(shirt.Bandit_Sack, 'Bandit_Rust');
  assert.equal(shirt.Bandit_Olive, 'Bandit_Olive');
  assert.equal(of('orc', 'orc-hero', 'body.Head.sharp').Orc_Body_Eye, 'OrcV_Eye_Red');
  assert.equal(of('orc', 'orc-hero', 'body.Head.sharp').Orc_Body_Skin, 'OrcV_Skin_ember_brown');
  assert.equal(of('orc', 'orc-shaman', 'body.UpperTorso').Orc_Body_Skin, 'OrcV_Cloth_Blue');
  assert.equal(character('orc', 'orc-shaman').parts.UpperTorso.unsafe, 'cloth-painted skin');
});

const bakeVariants = preset => listVariants(bake(withPresets([preset])))[preset.race];

test('female torsos are marked, for orcs and humans, on UpperTorso only', () => {
  const marked = c => Object.entries(c.parts).filter(([, p]) => p.female).map(([part]) => part);
  assert.deepEqual(marked(bakeOne({id: 'x', race: 'orc', role: 'x', recipe: 'warrior_woman'})), ['UpperTorso']);
  assert.deepEqual(marked(bakeOne({id: 'x', race: 'orc', role: 'x', recipe: 'lean_berserker'})), []);
  assert.deepEqual(marked(bakeOne(dressed('female-tall'))), ['UpperTorso']);
  assert.deepEqual(marked(bakeOne(dressed('heavy-man'))), []);
});

test('keys depend on mesh, variant and palette version only', () => {
  const variant = [['b', '2'], ['a', '1']];
  assert.match(variantKey('Mesh', variant), /^Mesh__[0-9a-f]{8}$/);
  assert.equal(variantKey('Mesh', variant), variantKey('Mesh', [...variant].reverse()));
  assert.notEqual(variantKey('Mesh', variant), variantKey('Mesh', [['a', '1'], ['b', '3']]));
  assert.notEqual(variantKey('Mesh', variant), variantKey('Mesh', variant, 2));
});

test('material rules cover every mesh of the people spec and fail on unknown ones', () => {
  const pieces = new Map([...Object.values(data.human.spec.fits), ...Object.values(data.human.spec.headFits)].flatMap(f => Object.entries(f).map(([piece, mesh]) => [mesh, piece])));
  for (const {name} of data.human.spec.meshes) assert.ok(humanMaterials(name, pieces.get(name) ?? null, data).length, name);
  assert.ok(humanMaterials('People_Head_woman', null, data).includes('Human_LipRose'));
  assert.ok(humanMaterials('People_Hair_ponytail', null, data).includes('Human_Leather'));
  assert.deepEqual(humanMaterials('People_Hair_bob', null, data), ['Human_Hair']);
  assert.throws(() => humanMaterials('People_Tail_man', null, data), /no material rule/);
  assert.throws(() => humanMaterials('People_Head_elf', null, data), /no material rule/);
  assert.throws(() => humanMaterials('Bandit_New_male', 'New', data), /no base piece/);
});

test('bad presets fail', () => {
  const hero = data.list.presets[0], orc = {id: 'o', race: 'orc', role: 'x', recipe: 'runt_scrapper'};
  const fails = (preset, message, over) => assert.throws(() => bake(withPresets([].concat(preset), over)), message);
  fails([hero, hero], /unique id/);
  fails({...hero, seed: 1}, /either a seed or picks/);
  fails({...hero, role: 'knight'}, /unknown role/);
  fails({id: 'a', race: 'human', role: 'bandit-thug', seed: 1}, /is a commoner/);
  fails({...hero, weaponId: 'Spoon'}, /unknown weapon/);
  fails({...hero, weaponId: 'SpearHuman', weaponClass: 'sword'}, /weaponClass sword is not the class of SpearHuman/);
  fails({...hero, weaponId: 'SpearHuman'}, /weaponClass undefined/);
  fails({...hero, weaponClass: 'spoon'}, /unknown weaponClass spoon/);
  fails({...hero, faction: 'knigth'}, /unknown faction/);
  fails({...hero, rank: 'Legend'}, /unknown rank/);
  fails({...hero, combatRole: 'dancer'}, /unknown combatRole/);
  fails({...orc, recipe: 'nobody'}, /unknown orc recipe/);
  fails({...orc, race: 'elf'}, /unknown race/);
  const without = {...orcSpec, modules: orcSpec.modules.filter(m => m.id !== 'body.Head.grunt')};
  fails(orc, /unresolved mesh body\.Head\.grunt/, {orc: {...data.orc, spec: without}});
  fails(hero, /unresolved mesh Human_LeftHand/, {body: {...data.body, meshes: data.body.meshes.filter(m => m.name !== 'Human_LeftHand')}});
  assert.throws(() => bake({...data, list: {heroes: {orc: 'nobody'}, presets: [orc]}}), /hero nobody/);
});

test('both preset files are baked; a second hero pointer or a repeated id fails', () => {
  assert.deepEqual(data.list.heroes, {orc: 'orc-hero', human: 'human-hero-knight'});
  assert.equal(baked.counts.human.presets, 38);
  const a = {heroes: {orc: 'orc-hero'}, presets: [data.list.presets[0]]};
  assert.throws(() => mergeLists([a, {heroes: {orc: 'orc-hero'}, presets: []}]), /two hero pointers for orc/);
  assert.throws(() => bake({...data, list: mergeLists([a, {...a, heroes: {}}])}), /unique id/);
});

test('enemy fields are baked', () => {
  const {weaponId, weaponClass, faction, rank, combatRole} = character('human', 'human-knight-champion');
  assert.deepEqual({weaponId, weaponClass, faction, rank, combatRole}, {weaponId: 'HammerHumanWarhammer', weaponClass: 'hammer', faction: 'knight', rank: 'Boss', combatRole: 'brawler'});
  assert.equal(character('human', 'human-thug-fat').faction, 'bandit');
  assert.equal(character('human', 'human-hero').faction, undefined);
});

test('looks: default, explicit, outside the key, refused where a mesh does not allow them', () => {
  const knight = data.list.presets.find(p => p.id === 'human-knight-footman'), {meshLooks} = spec;
  const looksOf = c => c.layers.filter(l => l.look).map(l => [l.slot, l.look]);
  assert.deepEqual(looksOf(character('human', 'human-knight-footman')), ['headgear', 'armour', 'pelvis'].map(slot => [slot, DEFAULT_LOOK]));
  // Every steel piece of the hero carries the look, and nothing else does.
  const hero = character('human', 'human-hero-knight').layers;
  assert.deepEqual(hero.filter(l => l.look), hero.filter(l => l.key.startsWith('People_Armour_')));
  assert.ok(hero.some(l => l.look) && hero.every(l => !l.look || l.look === DEFAULT_LOOK));
  const bronze = bakeOne({...knight, look: 'bronze'});
  assert.deepEqual(looksOf(bronze), ['headgear', 'armour', 'pelvis'].map(slot => [slot, 'bronze']));
  assert.deepEqual(bronze.layers.map(l => l.key), character('human', 'human-knight-footman').layers.map(l => l.key));
  const helm = 'People_Armour_Helm_Great_head-man';
  assert.deepEqual(file.races.human.looks, meshLooks[helm].looks);
  assert.deepEqual(file.races.orc.looks, []); // an empty Luau table
  for (const {mesh, uvLayout, looks} of Object.values(listVariants(baked).human)) {
    assert.deepEqual({uvLayout, looks}, meshLooks[mesh] ?? {uvLayout: undefined, looks: undefined}, mesh);
  }

  const fails = (preset, message, over) => assert.throws(() => bake(withPresets([preset], over)), message);
  fails({...knight, look: 'gold'}, /unknown look gold/);
  fails({...knight, look: 'toString'}, /unknown look toString/);
  fails(dressed('reference', {look: 'bronze'}), /no layer has looks/);
  fails({id: 'o', race: 'orc', role: 'x', recipe: 'runt_scrapper', look: 'bronze'}, /no layer has looks/);
  // The meshes decide, not the slot.
  const people = change => ({human: {...data.human, spec: {...spec, meshLooks: change}}});
  const {[helm]: own, ...others} = meshLooks;
  fails({...knight, look: 'bronze'}, /no layer has looks/, people({}));
  fails(knight, /unknown look steel_new/, people({...others, [helm]: {...own, looks: {bronze: own.looks.bronze}}}));
});

test('too many variants fail with the counts', () => {
  assert.deepEqual(MAX_VARIANTS, {human: 280, orc: 250});
  const presets = orcSpec.recipes.map((r, i) => ({id: `o${i}`, race: 'orc', role: 'x', recipe: r.id}));
  assert.throws(() => bake(withPresets(presets)), /more than 250 mesh variants for orc.*"presets":18,"variants":\d+/);
});

test('joints read from the specs equal the rig plus pivot offsets on every body type', () => {
  assert.equal(bodyTypes.length, 13);
  const offsets = data.body.rigPivotOffsets.offsets;
  for (const type of bodyTypes) {
    const {parts} = bakeOne(dressed(type));
    for (const [part, {key, attachments}] of Object.entries(parts)) {
      const name = key.split('__')[0], mesh = [...spec.meshes, ...data.body.meshes].find(m => m.name === name);
      assert.deepEqual(Object.keys(attachments).sort(), Object.keys(data.rig.parts[part].attachments).sort(), `${type} ${name}`);
      for (const [joint, at] of Object.entries(attachments)) {
        const rig = data.rig.parts[part].attachments[joint], offset = offsets[`${part}.${joint}`] ?? [0, 0, 0];
        close(at, [0, 1, 2].map(i => (rig[i] + offset[i] - mesh.centreInReferencePartStuds[i]) * spec.bodyTypes[type][part][i]), `${type} ${name}.${joint}`, 1.5e-4);
      }
    }
  }
  // Written by the baker before the people spec had attachments.
  const {attachments} = character('human', 'human-commoner-woman').parts.UpperTorso;
  assert.deepEqual(attachments.LeftShoulderRigAttachment, [-0.792, 0.4358, 0.0126]);
  assert.deepEqual(attachments.WaistRigAttachment, [0, -0.7824, 0.0126]);
});

test('a joint or hip height the specs do not confirm fails', () => {
  const people = over => ({human: {...data.human, spec: {...spec, ...over}}});
  const torso = rigAttachments => people({meshes: spec.meshes.map(m => (m.name === 'People_UpperTorso_female' ? {...m, rigAttachments} : m))});
  const fails = (over, message) => assert.throws(() => bake(withPresets([dressed('female')], over)), message);
  fails(torso(undefined), /People_UpperTorso_female: no NeckRigAttachment/);
  fails(torso({...spec.meshes.find(m => m.name === 'People_UpperTorso_female').rigAttachments, NeckRigAttachment: [0, 0.9, 0]}), /rig and spec disagree/);
  fails(people({hipHeightStuds: {...spec.hipHeightStuds, female: spec.hipHeightStuds.female + 1e-3}}), /hip height .* of female/);
  fails(people({hipHeightStuds: {}}), /hip height .* of female/);
});

test('one person per culture: clothes take the materials their mesh states', () => {
  for (const culture of Object.keys(data.human.manifest.cultureGroups)) {
    let seed = 1;
    while (compose(seed, data.human).culture !== culture) seed++;
    const person = compose(seed, data.human), {picks, colours} = picksOf(person, data.human);
    const preset = {id: 'x', race: 'human', role: person.role, picks, colours};
    const {layers} = bakeOne(preset), folk = Object.values(bakeVariants(preset)).filter(v => v.mesh.startsWith('People_Folk_'));
    assert.equal(layers.length, person.addons.length, culture);
    assert.equal(folk.length, new Set(person.addons.filter(m => m.startsWith('People_Folk_'))).size, culture);
    assert.equal(folk.length > 0, culture !== 'lowfolk', culture);
    for (const {mesh, materials} of folk) {
      const own = spec.meshes.find(m => m.name === mesh).materials;
      assert.deepEqual(materials, Object.fromEntries(own.map(m => [m, person.dye[mesh]?.[m] ?? m])), mesh);
    }
  }
});
