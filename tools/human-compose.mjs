#!/usr/bin/env node
// Composes modular human people from assets/characters/human-people.manifest.json: same seed, same person.
// node tools/human-compose.mjs compose --seed 1 --count 12 [--out recipes.json]
// node tools/human-compose.mjs stats [--count 1000]
// The recipes file is rendered by tools/gen/characters/human_people.py --recipes. No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const readJson = file => JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8'));

export function load() {
  const manifest = readJson('assets/characters/human-people.manifest.json');
  return {manifest, spec: readJson(manifest.spec)};
}

// mulberry32: 32-bit integer state, so a seed gives the same sequence everywhere.
export function prng(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), a | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function pick(random, options, weightOf = () => 1) {
  const weights = options.map(weightOf);
  let left = random() * weights.reduce((a, b) => a + b, 0);
  const index = weights.findIndex(w => (left -= w) < 0);
  if (index < 0) throw new Error(`no option left among ${options.join(', ')}`);
  return options[index];
}

const HAIR_PIECES = /^(Hair_|Mohawk)/;
const PART_ORDER = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];

export function compose(seed, {manifest, spec} = load()) {
  const random = prng(seed);
  const role = pick(random, Object.keys(manifest.roles), r => manifest.roles[r].weight);
  const weights = manifest.roles[role].weights;
  const choose = (slot, options, fallback = () => 1) => pick(random, options, o => weights[slot]?.[o] ?? fallback(o));

  const body = choose('body', Object.keys(manifest.bodies));
  const {family, headKind} = manifest.bodies[body];
  const tone = choose('skin', manifest.skin);
  const hairColour = choose('hairColour', manifest.hairColour);
  const allowed = name => {
    const injury = manifest.injury[name];
    return (!injury.headKinds || injury.headKinds.includes(headKind)) && (!injury.families || injury.families.includes(family));
  };
  const injury = choose('injury', Object.keys(manifest.injury).filter(allowed), o => manifest.injury[o].weight ?? 1);
  const top = choose('top', Object.keys(manifest.top));
  let outer = choose('outer', Object.keys(manifest.outer).filter(o => !manifest.outer[o].tops || manifest.outer[o].tops.includes(top)));
  let sleeves = manifest.outer[outer].replacesSleeves ? 'outer' : choose('sleeves', Object.keys(manifest.sleeves[top]));
  let arms = outer === 'coat' ? 'none' : choose('arms', Object.keys(manifest.arms));
  const legwear = choose('legwear', Object.keys(manifest.legwear));
  const hat = choose('hat', Object.keys(manifest.hat));
  const mask = choose('mask', Object.keys(manifest.mask));
  let footwear = choose('footwear', Object.keys(manifest.footwear));
  let belt = choose('belt', Object.keys(manifest.belt));
  let pouch = choose('pouch', Object.keys(manifest.pouch));

  const injuryDef = manifest.injury[injury];
  const face = injuryDef.face ?? choose('face', manifest.face[headKind]);
  // Under an open hat or headscarf the chosen style is replaced by its under-hat piece (never dropped for budget).
  let hair = manifest.hat[hat].hidesHair ? 'none' : choose('hairStyle', manifest.hairStyle[headKind]);
  if (manifest.hat[hat].underHat) {
    const under = Object.entries(manifest.underHat[headKind]).find(([, styles]) => styles.includes(hair));
    if (!under) throw new Error(`no under-hat piece for ${headKind}/${hair}`);
    hair = under[0];
  }
  // The "beard" face is a beard of its own, a mask covers one.
  const beard = manifest.mask[mask].hidesBeard || face === 'beard' ? 'none' : choose('beard', manifest.beard[headKind]);

  const colour = (slot, option) => {
    const rule = slot === 'legwear' ? manifest.dye.legwear : manifest.dye[slot][option];
    return rule ? {material: `Bandit_${rule.material}`, colour: `Bandit_${pick(random, rule.colours)}`} : null;
  };
  const dyes = {top: colour('top', top), legwear: colour('legwear', legwear), outer: colour('outer', outer), hat: colour('hat', hat), mask: colour('mask', mask)};

  const head = face === 'plain' ? `People_Head_${headKind}` : `Human_Head_${face.split('-').map(w => w[0].toUpperCase() + w.slice(1)).join('')}`;
  const swaps = [head, ...injuryDef.swaps ?? []];
  if (['female', 'heavy-man', 'heavy-woman'].includes(family)) {
    swaps.push(...PART_ORDER.filter(p => p !== 'Head' && !/(Hand|Foot)$/.test(p)).map(p => `People_${p}_${family}`));
  }

  const meshOf = piece => (spec.fits[family][piece] ?? spec.headFits[headKind][piece]);
  const build = () => {
    const dye = {};
    const addons = [...family === 'fat' ? ['Human_Belly_Shell'] : [], ...injuryDef.addons ?? []];
    const add = (pieces, slot) => {
      for (const piece of pieces) {
        if (injuryDef.removes?.includes(piece)) continue;
        const mesh = meshOf(piece);
        if (!mesh) throw new Error(`${piece} has no mesh for ${family}/${headKind}`);
        addons.push(mesh);
        if (dyes[slot] && dyes[slot].material !== dyes[slot].colour) dye[mesh] = {[dyes[slot].material]: dyes[slot].colour};
      }
    };
    add(manifest.top[top].pieces, 'top');
    add(manifest.sleeves[top][sleeves] ?? [], 'top');
    add(manifest.legwear[legwear].pieces, 'legwear');
    add(manifest.outer[outer].pieces ?? [], 'outer');
    add(manifest.arms[arms], 'arms');
    add(manifest.footwear[footwear], 'footwear');
    add(manifest.belt[belt] ?? [], 'belt');
    add(manifest.pouch[pouch], 'pouch');
    add(manifest.hat[hat].pieces ?? [], 'hat');
    add(manifest.mask[mask].pieces ?? [], 'mask');
    add(injuryDef.pieces ?? [], 'injury');
    if (hair !== 'none') {
      if (HAIR_PIECES.test(hair)) add([hair], 'hair');
      else addons.push(`People_Hair_${hair}`);
    }
    if (beard !== 'none') addons.push(`People_Beard_${beard}${headKind === 'heavy-man' ? '_heavy' : ''}`);
    return {addons, dye};
  };
  const triangles = addons => {
    const names = Object.fromEntries(PART_ORDER.map(p => [p, p === 'Head' ? 'Human_Head' : `Human_${p}`]));
    const hosts = Object.fromEntries(spec.meshes.map(m => [m.name, m.r15Part]));
    for (const swap of swaps) names[hosts[swap] ?? (swap.startsWith('Human_Head') ? 'Head' : swap.split('_')[1])] = swap;
    return [...Object.values(names), ...addons].reduce((sum, name) => {
      if (!Number.isFinite(spec.triangles[name])) throw new Error(`no triangle count for ${name}`);
      return sum + spec.triangles[name];
    }, 0);
  };

  // Over budget: drop the optional pieces, one after the other.
  let built = build();
  for (const drop of [() => { pouch = 'none'; }, () => { arms = 'none'; }, () => { footwear = 'shoes'; }, () => { belt = 'none'; }, () => { if (outer === 'coat') { outer = 'vest'; sleeves = 'short'; dyes.outer = null; } }]) {
    if (triangles(built.addons) <= manifest.maxTriangles) break;
    drop();
    built = build();
  }
  if (triangles(built.addons) > manifest.maxTriangles) throw new Error(`seed ${seed}: over the triangle limit`);
  return {
    id: `person-${seed}`, seed, role, body, family, headKind, tone, hairColour,
    slots: {face, injury, hair, beard, top, sleeves, legwear, outer, arms, hat, mask, footwear, belt, pouch},
    swaps, addons: built.addons, dye: built.dye, triangles: triangles(built.addons),
  };
}

// What can be told apart by looking: hidden slots are left out (hair and beard are already "none" under
// headwear and mask; a mask covers nose and mouth, a hood the ears).
export function signature(person) {
  const {hat, mask, hair, beard} = person.slots;
  let face = person.slots.face;
  if (mask !== 'none' && ['stubble', 'beard', 'broken-nose', 'missing-tooth'].includes(face)) face = 'plain';
  if (hat === 'hood' && face === 'missing-ear') face = 'plain';
  const head = name => (name.includes('Head_') && !name.startsWith('Bandit_') ? `head ${person.headKind} ${face}` : name);
  const shape = [person.body, ...[...person.swaps.map(head), ...person.addons].sort()];
  const hairShows = hair !== 'none' || beard !== 'none';
  const dye = Object.entries(person.dye).map(([mesh, map]) => `${mesh}=${Object.values(map)}`).sort();
  return {geometry: shape.join('|'), full: [...shape, ...dye, person.tone, hairShows ? person.hairColour : ''].join('|')};
}

export function stats(count = 1000, data = load()) {
  const geometry = new Set(), full = new Set();
  let maxTriangles = 0;
  for (let seed = 1; seed <= count; seed++) {
    const person = compose(seed, data);
    const s = signature(person);
    geometry.add(s.geometry);
    full.add(s.full);
    maxTriangles = Math.max(maxTriangles, person.triangles);
  }
  return {seeds: count, distinctVisible: full.size, repeatRate: 1 - full.size / count, distinctGeometry: geometry.size, geometryRepeatRate: 1 - geometry.size / count, maxTriangles};
}

function main([command, ...args]) {
  const options = {seed: 1, count: command === 'stats' ? 1000 : 12};
  for (let i = 0; i < args.length; i += 2) options[args[i].replace(/^--/, '')] = args[i + 1];
  if (command === 'stats') return console.log(JSON.stringify(stats(Number(options.count)), null, 2));
  if (command !== 'compose') {
    console.error('usage: human-compose.mjs compose [--seed n] [--count n] [--out file] | stats [--count n]');
    process.exitCode = 2;
    return;
  }
  const data = load();
  const recipes = Array.from({length: Number(options.count)}, (_, i) => compose(Number(options.seed) + i, data));
  const text = `${JSON.stringify({recipes}, null, 2)}\n`;
  if (options.out) fs.writeFileSync(options.out, text);
  else process.stdout.write(text);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) main(process.argv.slice(2));
