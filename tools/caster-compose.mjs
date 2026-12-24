#!/usr/bin/env node
// Seeded caster composer: the kit composer of tools/human-compose.mjs, unchanged, on the casters manifest
// (assets/characters/human-casters.manifest.json). The stock CLI hardcodes the people manifest, so this thin wrapper
// binds the manifest and rewrites the generatedBy line of the parts file.
// node tools/caster-compose.mjs compose [--seed 1] [--count 12] [--out recipes.json]
// node tools/caster-compose.mjs select --pick body.tall --pick skin.aged ... [--colour outer=Moss] [--tier outer=Rare] [--wear outer=0.2] [--out file]
// node tools/caster-compose.mjs stats [--count 1000]
// node tools/caster-compose.mjs parts [--check]
// The recipes file is rendered by tools/gen/characters/human_mage.py --recipes FILE --render DIR. No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {compose, load, picksOf, prng, select, signature, stats} from './human-compose.mjs';
import {buildParts, renderParts} from './kit-parts.mjs';

export {buildParts, picksOf, prng, signature};
const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const MANIFEST = 'assets/characters/human-casters.manifest.json';
const STOCK_GENERATED_BY = 'node tools/human-compose.mjs parts';
export const GENERATED_BY = 'node tools/caster-compose.mjs parts';

export const loadCasters = () => load(MANIFEST);
export const composeCaster = (seed, data = loadCasters()) => compose(seed, data);
export const selectCaster = (input, data = loadCasters()) => select(input, data);
export const casterStats = (count = 1000, data = loadCasters()) => stats(count, data);

// The parts file of the kit, with the generatedBy of this command (buildParts hardcodes the stock one).
export function casterParts(data = loadCasters()) {
  const kit = buildParts(data);
  if (kit.generatedBy !== STOCK_GENERATED_BY) throw new Error(`unexpected generatedBy ${kit.generatedBy}`);
  return {...kit, generatedBy: GENERATED_BY};
}

export function renderCasterParts(data = loadCasters()) {
  const text = renderParts(data);
  if (!text.includes(`"generatedBy": "${STOCK_GENERATED_BY}"`)) throw new Error('parts file has no stock generatedBy line');
  return text.replace(STOCK_GENERATED_BY, GENERATED_BY);
}

// What the manifest allows, counted from its option lists (not sampled). "geometry" = distinct sets of meshes;
// "visible" also multiplies the skin tones and the recolours of the worn dyed pieces. Hair colour is a single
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
        const dyes = (m.dye.outer[outer]?.colours.length ?? 1) * (m.dye.hat[hat]?.colours.length ?? 1)
          * m.dye.top[top].colours.length * m.dye.legwear.colours.length;
        visible += base * sleeves * m.skin.length * m.hairColour.length * dyes;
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
    return console.log(JSON.stringify({...stats(Number(options.count), data), allowed: combinations(data)}, null, 2));
  }
  const emit = recipes => {
    const text = `${JSON.stringify({recipes}, null, 2)}\n`;
    if (options.out) fs.writeFileSync(options.out, text);
    else process.stdout.write(text);
  };
  if (command === 'compose') return emit(Array.from({length: Number(options.count)}, (_, i) => compose(Number(options.seed) + i, data)));
  if (command === 'select') {
    const pairs = (list, value = v => v) => Object.fromEntries(list.map(p => { const [k, v] = p.split('='); return [k, value(v)]; }));
    return emit([select({picks: repeated.pick, colours: pairs(repeated.colour), tier: pairs(repeated.tier), wear: pairs(repeated.wear, v => (v ? Number(v) : NaN)), kind: options.kind}, data)]);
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
