#!/usr/bin/env node
// Seeded caster composer: the kit composer of tools/human-compose.mjs, unchanged, on the casters manifest
// (assets/characters/human-casters.manifest.json). The stock CLI hardcodes the people manifest, so this thin wrapper
// binds the manifest, rewrites the generatedBy line of the parts file and adds the COLOURWAY: one fixed material map per
// caster (manifest `colourways`), applied to every worn mesh, so a wizard has one muted base colour (grey, dark or
// off-white) with a shade and a trim. The colourway is drawn from its own PRNG stream, so every other pick of a seed
// is the one the stock composer makes. (A colourway is not a skin tone: the skin is the `tone` of a recipe.)
// node tools/caster-compose.mjs compose [--seed 1] [--count 12] [--out recipes.json]
// node tools/caster-compose.mjs select --pick body.tall --pick skin.aged ... --colourway dark [--colourway grey] [--tier outer=Rare] [--wear outer=0.2] [--out file]
// node tools/caster-compose.mjs stats [--count 1000]
// node tools/caster-compose.mjs parts [--check]
// The recipes file is rendered by tools/gen/characters/human_mage.py --recipes FILE --render DIR. No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {compose, load, picksOf as basePicksOf, prng, select, signature} from './human-compose.mjs';
import {buildParts, fill} from './kit-parts.mjs';

export {buildParts, prng, signature};
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const MANIFEST = 'assets/characters/human-casters.manifest.json';
const STOCK_GENERATED_BY = 'node tools/human-compose.mjs parts';
export const GENERATED_BY = 'node tools/caster-compose.mjs parts';

export const loadCasters = () => load(MANIFEST);

const COLOURWAY_SALT = 0x5bd1e995;
// The colourway of a seed: its own stream, never the one of the slot picks.
export function colourwayOf(seed, data = loadCasters()) {
  const names = Object.keys(data.manifest.colourways.ways);
  return names[Math.floor(prng((Math.imul(seed >>> 0, 0x9e3779b1) ^ COLOURWAY_SALT) >>> 0)() * names.length)];
}

// The dye map of a colourway: for every worn mage mesh (hair, beard and brows carry their own colour) the materials of the
// map are remapped to the colourway's base, shade or trim colour. Iron and the hair colours stay.
export function colourwayDye(colourway, addons, data = loadCasters()) {
  const {manifest: m} = data;
  const {map, ways, skipMeshes} = m.colourways;
  const way = ways[colourway];
  if (!way) throw new Error(`unknown colourway ${colourway}`);
  const prefix = fill(m.names.dye, {name: ''});
  const remap = Object.fromEntries(Object.entries(map).filter(([material]) => way[map[material]] !== material)
    .map(([material, role]) => [prefix + material, prefix + way[role]]));
  const skip = new RegExp(skipMeshes);
  return Object.fromEntries(addons.filter(mesh => mesh.startsWith(prefix) && !skip.test(mesh)).map(mesh => [mesh, {...remap}]));
}

const withColourway = (person, colourway, data) => {
  if (Object.keys(person.dye).length) throw new Error('the stock composer dyed a piece: the manifest has recolours left');
  return {...person, colourway, dye: colourwayDye(colourway, person.addons, data)};
};

export const composeCaster = (seed, data = loadCasters()) => withColourway(compose(seed, data), colourwayOf(seed, data), data);

// select needs the colourway of the caster (a `colourway` entry next to the picks; recolours of single slots do not exist).
export function selectCaster({colourway, ...input} = {}, data = loadCasters()) {
  if (colourway === undefined) throw new Error(`pick required for colourway (${Object.keys(data.manifest.colourways.ways).join(', ')})`);
  if (!Object.hasOwn(data.manifest.colourways.ways, colourway)) throw new Error(`unknown colourway ${colourway}`);
  return withColourway(select(input, data), colourway, data);
}

// The selectCaster() input that rebuilds a caster recipe.
export const picksOf = (recipe, data = loadCasters()) => ({...basePicksOf({...recipe, dye: {}}, data), colourway: recipe.colourway});

export function casterStats(count = 1000, data = loadCasters()) {
  const geometry = new Set(), full = new Set();
  let maxTriangles = 0;
  for (let seed = 1; seed <= count; seed++) {
    const person = composeCaster(seed, data);
    const sig = signature(person);
    geometry.add(sig.geometry);
    full.add(sig.full);
    maxTriangles = Math.max(maxTriangles, person.triangles);
  }
  return {seeds: count, distinctVisible: full.size, repeatRate: 1 - full.size / count, distinctGeometry: geometry.size, geometryRepeatRate: 1 - geometry.size / count, maxTriangles};
}

// The parts file of the kit: the stock parts plus the colourways, with the generatedBy of this command.
export function casterParts(data = loadCasters()) {
  const kit = buildParts(data);
  if (kit.generatedBy !== STOCK_GENERATED_BY) throw new Error(`unexpected generatedBy ${kit.generatedBy}`);
  const {map, ways, skipMeshes} = data.manifest.colourways;
  return {...kit, generatedBy: GENERATED_BY, colourways: {materialPrefix: fill(data.manifest.names.dye, {name: ''}), map, ways, skipMeshes}};
}

export function renderCasterParts(data = loadCasters()) {
  const {parts, ...kit} = casterParts(data);
  const head = JSON.stringify(kit, null, 2).slice(0, -2);
  return `${head},\n  "parts": [\n${parts.map(p => `    ${JSON.stringify(p)}`).join(',\n')}\n  ]\n}\n`;
}

// What the manifest allows, counted from its option lists (not sampled). "geometry" = distinct sets of meshes;
// "visible" also multiplies the skin tones, the hair colours and the colourways. Hair colour is a single
// option, because the hair and beard pieces carry their own white and the plain head's brows are covered. An outer
// is only counted on the tops it lists (`tops`), and the sleeves belong to their top.
export function combinations(data = loadCasters()) {
  const {manifest: m} = data;
  const n = o => Object.keys(o).length;
  const base = n(m.bodies) * n(m.legwear) * n(m.footwear) * m.hairStyle.man.length * m.beard.man.length * n(m.belt)
    * n(m.arms) * n(m.mask) * n(m.pouch) * m.face.man.length * n(m.injury);
  let geometry = 0, visible = 0;
  for (const top of Object.keys(m.top)) {
    const sleeves = n(m.sleeves[top]);
    for (const outer of Object.keys(m.outer).filter(o => !m.outer[o].tops || m.outer[o].tops.includes(top))) {
      for (const hat of Object.keys(m.hat)) {
        geometry += base * sleeves;
        visible += base * sleeves * m.skin.length * m.hairColour.length * n(m.colourways.ways);
      }
    }
  }
  return {geometry, visibleWithSkinAndDyes: visible};
}

function main([command, ...args]) {
  const options = {seed: 1, count: command === 'stats' ? 1000 : 12};
  const repeated = {pick: [], colour: [], tier: [], wear: []};
  for (let i = 0; i < args.length; i += 2) {
    const key = args[i].replace(/^--/, '');
    if (key === 'check') { options.check = true; i -= 1; continue; }
    if (args[i + 1] === undefined) throw new Error(`${args[i]} takes a value`);
    if (Object.hasOwn(repeated, key)) repeated[key].push(args[i + 1]);
    else options[key] = args[i + 1];
  }
  const data = loadCasters();
  if (command === 'stats') {
    return console.log(JSON.stringify({...casterStats(Number(options.count), data), allowed: combinations(data)}, null, 2));
  }
  const emit = recipes => {
    const text = `${JSON.stringify({recipes}, null, 2)}\n`;
    if (options.out) fs.writeFileSync(options.out, text);
    else process.stdout.write(text);
  };
  if (command === 'compose') return emit(Array.from({length: Number(options.count)}, (_, i) => composeCaster(Number(options.seed) + i, data)));
  if (command === 'select') {
    const pairs = (list, value = v => v) => Object.fromEntries(list.map(p => { const [k, v] = p.split('='); return [k, value(v)]; }));
    return emit([selectCaster({picks: repeated.pick, colours: pairs(repeated.colour), colourway: options.colourway, tier: pairs(repeated.tier), wear: pairs(repeated.wear, v => (v ? Number(v) : NaN)), kind: options.kind}, data)]);
  }
  if (command === 'parts') {
    const file = path.join(ROOT, data.manifest.partsFile), text = renderCasterParts(data);
    if (!options.check) return fs.writeFileSync(file, text);
    if (fs.existsSync(file) && fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') === text) return console.log(`${data.manifest.partsFile} is current`);
    console.error(`${data.manifest.partsFile} is stale: run node tools/caster-compose.mjs parts`);
    process.exitCode = 1;
    return;
  }
  console.error('usage: caster-compose.mjs compose [--seed n] [--count n] [--out file] | select --pick slot.option ... | stats [--count n] | parts [--check]');
  process.exitCode = 2;
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
