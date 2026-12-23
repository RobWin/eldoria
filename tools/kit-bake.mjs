#!/usr/bin/env node
// Bakes the character presets of assets/characters/kit-presets.json into src/shared/Eldoria/CharacterKitData.luau:
// library mesh keys, sizes, attachment positions and layer offsets per R15 part (docs/CHARACTER-VARIANTS.md, "Runtime kit").
// Composing stays in tools/human-compose.mjs; orc recipes are the moduleIds of the orc spec.
// node tools/kit-bake.mjs [--check] [--variants FILE]     --variants also writes key -> mesh and materials (library input).
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {compose, load as loadHuman, select} from './human-compose.mjs';
import {load as loadOrc} from './orc-parts.mjs';
import {PART_ORDER, fill, slotPieces} from './kit-parts.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const PRESETS = 'assets/characters/kit-presets.json';
export const OUTPUT = 'src/shared/Eldoria/CharacterKitData.luau';
export const PALETTE_VERSION = 1; // raise it when the colour behind a material name changes: every key changes
export const MAX_VARIANTS = 250; // per race
export const MAX_CHARACTERS = 190000; // a Studio script holds less than 200000

const readJson = file => JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8'));
const title = word => word[0].toUpperCase() + word.slice(1);
const round = v => Math.round(v * 1e4) / 1e4 + 0;
const vec = (id, ...v) => {
  if (v.length !== 3 || !v.every(Number.isFinite)) throw new Error(`${id}: not a finite vector`);
  return v.map(round);
};
// (a - b) * scale per axis, the one formula of both generators for attachments and layer offsets.
const scaled = (id, a, b, scale) => vec(id, ...[0, 1, 2].map(i => (a[i] - b[i]) * scale[i]));
const near = (a, b, tolerance) => a.length >= 3 && [0, 1, 2].every(i => Math.abs(a[i] - b[i]) <= tolerance);

export function load() {
  const human = loadHuman();
  const weapons = fs.readFileSync(path.join(ROOT, 'src/shared/Eldoria/WeaponDefs.luau'), 'utf8');
  return {
    list: readJson(PRESETS), human, body: readJson('assets/specs/characters-human-body-v1.json'),
    orc: loadOrc(), rig: readJson('assets/specs/r15-reference-rig.json'),
    weaponIds: new Set([...weapons.matchAll(/\bid = "(\w+)"/g)].map(m => m[1])),
  };
}

// HipHeight = lowest point of the foot mesh below the bottom of the HumanoidRootPart (where its RootRigAttachment sits):
//   (root - hip) in LowerTorso + (hip - knee) + (knee - ankle) + (ankle + foot Size.Y / 2), all scaled Y values;
// attachments are relative to the mesh centre, so the foot ends at -Size.Y / 2. The longer leg stands on the ground.
// Soles and foot wraps are layers and not counted.
export function hipHeight(parts) {
  const y = (part, name) => {
    const at = parts[part].attachments[`${name}RigAttachment`];
    if (!at) throw new Error(`${part}: no ${name}RigAttachment`);
    return at[1];
  };
  return round(Math.max(...['Left', 'Right'].map(s => y('LowerTorso', 'Root') - y('LowerTorso', `${s}Hip`)
    + y(`${s}UpperLeg`, `${s}Hip`) - y(`${s}UpperLeg`, `${s}Knee`)
    + y(`${s}LowerLeg`, `${s}Knee`) - y(`${s}LowerLeg`, `${s}Ankle`)
    + y(`${s}Foot`, `${s}Ankle`) + parts[`${s}Foot`].size[1] / 2)));
}

// ---------------------------------------------------------------- human
const HAIR_WITH_BAND = ['ponytail', 'topknot', 'braids', 'under-tail', 'under-braid']; // Human_Leather bands (human_people.py)

// Materials of a human mesh. Meshes of the people spec carry none: garments take them from their base piece (as
// kit-parts.mjs does), heads, hair and limbs follow human_people.py. Naming a material a mesh does not use is harmless.
export function humanMaterials(mesh, piece, {human, body}) {
  const own = body.meshes.find(m => m.name === mesh);
  if (own) return own.materials;
  if (piece) {
    const name = fill(human.manifest.names.basePiece, {piece});
    const source = human.baseSpec.pieces.find(p => p.name === name);
    if (source) return source.materials;
    throw new Error(`${mesh}: no base piece ${name}, so no materials`);
  }
  const [, kind, rest] = mesh.match(/^People_([A-Za-z]+)_(.+)$/) ?? [];
  if (kind === 'Head' && Object.hasOwn(human.manifest.sexOfHeadKind, rest)) {
    const lip = human.manifest.sexOfHeadKind[rest] === 'female' ? 'Human_LipRose' : 'Human_Lip';
    return ['Human_Skin', 'Human_EyeWhite', 'Human_Hair', 'Human_Mouth', lip, 'Human_Iris'];
  }
  if (kind === 'Hair') return HAIR_WITH_BAND.includes(rest) ? ['Human_Hair', 'Human_Leather'] : ['Human_Hair'];
  if (kind === 'Beard') return ['Human_Hair'];
  if (PART_ORDER.includes(kind) && human.manifest.bodySwapFamilies.includes(rest)) {
    if (kind.endsWith('Torso')) return ['Human_Skin', 'Human_Linen']; // chest band and briefs
    return body.meshes.find(m => m.name === `Human_${kind}`).materials;
  }
  throw new Error(`${mesh}: no material rule`);
}

const humanMaterial = (person, mesh, material) => {
  if (material === 'Human_Skin' || material === 'Human_Stubble') return `${material}_${title(person.tone)}`;
  if (material === 'Human_Hair' || /^Bandit_(Hair|Sheen)/.test(material)) return `Human_Hair_${title(person.hairColour)}`;
  return person.dye[mesh]?.[material] ?? material;
};

function humanCharacter(preset, data) {
  const {human, body, rig} = data;
  const {manifest, spec, baseSpec} = human;
  if ((preset.seed === undefined) === (preset.picks === undefined)) throw new Error('needs either a seed or picks');
  const person = preset.picks ? select({picks: preset.picks, colours: preset.colours, id: preset.id}, human) : compose(preset.seed, human);
  if (!Object.hasOwn(manifest.roles, preset.role)) throw new Error(`unknown role ${preset.role}`);
  if (person.role && person.role !== preset.role) throw new Error(`seed ${preset.seed} is a ${person.role}, not a ${preset.role}`);

  const meshOf = name => {
    const found = [...body.meshes, ...spec.meshes, ...baseSpec.pieces].filter(m => m.name === name);
    if (found.length !== 1) throw new Error(`${found.length ? 'ambiguous' : 'unresolved'} mesh ${name}`);
    return found[0];
  };
  const scales = spec.bodyTypes[person.body] ?? body.bodyTypes[person.body]?.scaleXYZ;
  if (!scales) throw new Error(`no scales for body ${person.body}`);
  const variant = (mesh, piece) => humanMaterials(mesh, piece, data).map(m => [m, humanMaterial(person, mesh, m)]);

  const names = Object.fromEntries(PART_ORDER.map(p => [p, `Human_${p}`]));
  for (const swap of person.swaps) names[meshOf(swap).r15Part] = swap;
  const injured = manifest.injury[person.slots.injury].swaps ?? [];
  const parts = {};
  for (const part of PART_ORDER) {
    const mesh = meshOf(names[part]), centre = mesh.centreInReferencePartStuds, attachments = {};
    for (const [name, at] of Object.entries(rig.parts[part].attachments)) {
      const offset = body.rigPivotOffsets.offsets[`${part}.${name}`] ?? [0, 0, 0];
      const moved = [0, 1, 2].map(i => at[i] + offset[i]);
      const stated = mesh.rigAttachments?.[name];
      if (stated && !near(moved, stated, 1e-3)) throw new Error(`${mesh.name}.${name}: rig and spec disagree`);
      attachments[name] = scaled(`${mesh.name}.${name}`, moved, centre, scales[part]);
    }
    parts[part] = {
      mesh: mesh.name, variant: variant(mesh.name, null), size: scaled(mesh.name, mesh.sizeStuds, [0, 0, 0], scales[part]), attachments,
      ...injured.includes(mesh.name) ? {unsafe: 'injury swap'} : {},
    };
  }

  const worn = new Map([
    ...(manifest.familyAddons[person.family] ?? []).map(m => [m, {slot: 'body', piece: null}]),
    ...(manifest.injury[person.slots.injury].addons ?? []).map(m => [m, {slot: 'injury', piece: null}]),
  ]);
  for (const slot of Object.keys(person.slots).filter(s => s !== 'face')) {
    for (const {piece, mesh} of slotPieces(human, slot, person.slots, person.family, person.headKind)) worn.set(mesh, {slot, piece});
  }
  const layers = person.addons.map(name => {
    if (!worn.has(name)) throw new Error(`${name}: no slot`);
    const {slot, piece} = worn.get(name), mesh = meshOf(name), part = mesh.r15Part;
    return {
      part, slot, mesh: name, variant: variant(name, piece), size: scaled(name, mesh.sizeStuds, [0, 0, 0], scales[part]),
      offset: scaled(name, mesh.centreInReferencePartStuds, meshOf(names[part]).centreInReferencePartStuds, scales[part]),
    };
  });
  return {bodyType: person.body, parts, layers, crossCheck: [body, spec]};
}

// ---------------------------------------------------------------- orc
const UNDERCLOTHES = ['loincloth', 'shorts_rag']; // the orc body has no painted underclothes
const INJURY_STYLES = ['hook', 'peg'];

function orcCharacter(preset, {orc: {manifest, spec}}) {
  const recipe = spec.recipes.find(r => r.id === preset.recipe);
  if (!recipe) throw new Error(`unknown orc recipe ${preset.recipe}`);
  const type = spec.bodyTypes[recipe.bodyType];
  const modules = recipe.moduleIds.map(id => spec.modules.find(m => m.id === id) ?? (() => { throw new Error(`unresolved mesh ${id}`); })());
  const skins = {Orc_Body_Skin: `OrcV_Skin_${recipe.skinTone}`, Orc_Body_SkinDark: `OrcV_SkinDark_${recipe.skinTone}`};
  const variant = m => m.materials.map(material => {
    const cover = m.kind === 'body' && skins[material] && recipe.skinOverrides[m.r15Part]?.material;
    return [material, cover || (recipe.recolor[material] ?? skins[material] ?? material)];
  });
  const size = m => scaled(m.id, m.bboxSizeStuds, [0, 0, 0], type.scalesByPart[m.r15Part]);

  const parts = {}, bodies = {};
  for (const m of modules.filter(m => m.kind === 'body')) {
    const part = m.r15Part, scale = type.scalesByPart[part];
    if (parts[part]) throw new Error(`two body meshes on ${part}`);
    const centre = m.bboxCentreInPartStuds.map((c, i) => c * scale[i]);
    const unsafe = INJURY_STYLES.includes(m.style) ? 'injury swap' : recipe.skinOverrides[part] ? 'cloth-painted skin' : null;
    bodies[part] = m;
    parts[part] = {
      mesh: m.id, variant: variant(m), size: size(m),
      attachments: Object.fromEntries(Object.entries(type.scaledAttachmentsStuds[part]).map(([name, at]) => [name, scaled(`${m.id}.${name}`, at, centre, [1, 1, 1])])),
      ...unsafe ? {unsafe} : {},
    };
  }
  const layers = modules.filter(m => m.kind !== 'body').map(m => {
    const [part, name] = [m.r15Part, m.slot.replace(/^(Left|Right)/, '')];
    if (!bodies[part]) throw new Error(`${m.id}: no body mesh on ${part}`);
    const slot = UNDERCLOTHES.includes(m.style) ? 'underclothes' : manifest.slotOf[name];
    if (!slot) throw new Error(`${m.id}: no slot`);
    return {part, slot, mesh: m.id, variant: variant(m), size: size(m),
      offset: scaled(m.id, m.bboxCentreInPartStuds, bodies[part].bboxCentreInPartStuds, type.scalesByPart[part])};
  });
  return {bodyType: recipe.bodyType, parts, layers, crossCheck: [spec]};
}

// ---------------------------------------------------------------- bake
// No spec has this block yet. Expected shape: rigByBodyType[bodyType][mesh] = {sizeStuds?, attachments?}, already
// scaled and relative to the mesh centre. It only confirms the formulas above, it never replaces them.
function checkRigBlock({bodyType, parts, crossCheck}) {
  const blocks = crossCheck.map(spec => spec.rigByBodyType).filter(Boolean);
  if (!blocks.length) return;
  let compared = 0;
  for (const {mesh, size, attachments} of Object.values(parts)) {
    for (const stated of blocks.map(block => block[bodyType]?.[mesh]).filter(Boolean)) {
      for (const [name, value, own] of [['sizeStuds', stated.sizeStuds, size], ...Object.entries(stated.attachments ?? {}).map(([n, v]) => [n, v, attachments[n]])]) {
        if (!value) continue;
        if (!own || !near(value, own, 2e-3)) throw new Error(`rigByBodyType disagrees on ${bodyType}/${mesh}.${name}`);
        compared++;
      }
    }
  }
  if (!compared) throw new Error(`rigByBodyType has nothing to compare for ${bodyType}`);
}

export function variantKey(mesh, variant, version = PALETTE_VERSION) {
  const sorted = [...variant].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
  return `${mesh}__${crypto.createHash('sha256').update(JSON.stringify([version, sorted])).digest('hex').slice(0, 8)}`;
}

const RACES = {human: humanCharacter, orc: orcCharacter};

export function bake(data = load()) {
  const races = {}, ids = new Set();
  for (const preset of data.list.presets) {
    try {
      if (!/^[a-z0-9-]+$/.test(preset.id ?? '') || ids.has(preset.id)) throw new Error('needs a unique id of a-z, 0-9 and -');
      ids.add(preset.id);
      if (!Object.hasOwn(RACES, preset.race)) throw new Error(`unknown race ${preset.race}`);
      if (typeof preset.role !== 'string' || !/^[a-z-]+$/.test(preset.role)) throw new Error('needs a role');
      if (preset.weaponId !== undefined && !data.weaponIds.has(preset.weaponId)) throw new Error(`unknown weapon ${preset.weaponId}`);
      const race = races[preset.race] ??= {hero: data.list.heroes[preset.race] ?? null, variants: new Map(), bases: new Map(), layers: new Map(), presets: []};
      const character = RACES[preset.race](preset, data);
      const missing = PART_ORDER.filter(p => !character.parts[p]);
      if (missing.length) throw new Error(`no body mesh on ${missing}`);
      checkRigBlock(character);
      const key = ({mesh, variant}) => {
        const k = variantKey(mesh, variant), materials = Object.fromEntries(variant);
        if (race.variants.has(k) && JSON.stringify(race.variants.get(k).materials) !== JSON.stringify(materials)) throw new Error(`hash collision on ${k}`);
        race.variants.set(k, {mesh, materials});
        return k;
      };
      // 1-based index of an identical entry (Luau arrays).
      const index = (map, entry) => {
        const text = luau(entry);
        if (!map.has(text)) map.set(text, map.size + 1);
        return map.get(text);
      };
      race.presets.push({
        id: preset.id, role: preset.role, ...preset.weaponId ? {weaponId: preset.weaponId} : {}, hipHeight: hipHeight(character.parts),
        parts: PART_ORDER.map(part => {
          const {size, attachments, unsafe} = character.parts[part];
          return index(race.bases, {part, key: key(character.parts[part]), size, ...unsafe ? {unsafe} : {}, attachments});
        }),
        layers: character.layers.map(layer => index(race.layers, {part: layer.part, slot: layer.slot, key: key(layer), size: layer.size, offset: layer.offset})),
      });
    } catch (error) {
      throw new Error(`preset ${preset.id}: ${error.message}`);
    }
  }
  for (const [race, id] of Object.entries(data.list.heroes)) {
    if (!races[race]?.presets.some(p => p.id === id)) throw new Error(`hero ${id} is not a ${race} preset`);
  }
  const counts = Object.fromEntries(Object.entries(races).map(([race, r]) => [race, {presets: r.presets.length, variants: r.variants.size}]));
  if (Object.values(counts).some(c => c.variants > MAX_VARIANTS)) {
    throw new Error(`more than ${MAX_VARIANTS} mesh variants for a race, remove whole presets: ${JSON.stringify(counts)}`);
  }
  return {races, counts};
}

const luau = value => {
  if (Array.isArray(value)) return `{${value.map(luau).join(',')}}`;
  if (value && typeof value === 'object') return `{${Object.entries(value).map(([k, v]) => `${k}=${luau(v)}`).join(',')}}`;
  if (typeof value === 'number' && Number.isFinite(value)) return String(value);
  if (typeof value === 'string') return JSON.stringify(value);
  throw new Error(`cannot write ${value}`);
};

export function render({races}) {
  const lines = list => list.map(x => `${x},`).join('\n');
  const text = `-- Generated by "node tools/kit-bake.mjs" from ${PRESETS}. Do not edit.
-- parts and layers of a preset are 1-based indexes into bases and layers of its race; studs, relative to the mesh centre.
return {
paletteVersion=${PALETTE_VERSION},
races={
${Object.entries(races).map(([race, r]) => `${race}={
${r.hero ? `hero=${luau(r.hero)},\n` : ''}bases={
${lines([...r.bases.keys()])}
},
layers={
${lines([...r.layers.keys()])}
},
presets={
${lines(r.presets.map(luau))}
},
},`).join('\n')}
},
}
`;
  if (text.length >= MAX_CHARACTERS) throw new Error(`${text.length} characters, the limit is ${MAX_CHARACTERS}: remove presets`);
  return text;
}

export const listVariants = ({races}) => Object.fromEntries(Object.entries(races).map(([race, r]) => [race,
  Object.fromEntries([...r.variants].sort(([a], [b]) => (a < b ? -1 : 1)))]));

function main(args) {
  const at = args.indexOf('--variants');
  const variantsFile = at < 0 ? null : args[at + 1];
  if ((at >= 0 && !variantsFile) || args.some((a, i) => a !== '--check' && a !== '--variants' && !(at >= 0 && i === at + 1))) {
    throw new Error('usage: kit-bake.mjs [--check] [--variants FILE]');
  }
  const baked = bake(), text = render(baked), file = path.join(ROOT, OUTPUT);
  if (variantsFile) fs.writeFileSync(variantsFile, `${JSON.stringify(listVariants(baked), null, 1)}\n`);
  if (!args.includes('--check')) fs.writeFileSync(file, text);
  else if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') !== text) throw new Error(`${OUTPUT} is stale: run node tools/kit-bake.mjs`);
  console.log(`${OUTPUT}: ${text.length} characters, ${JSON.stringify(baked.counts)}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
