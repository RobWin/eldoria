#!/usr/bin/env node
// Composes modular people from a kit manifest (default assets/characters/human-people.manifest.json):
// same seed, same person. `select` builds a person from explicit part ids under the same rules.
// node tools/human-compose.mjs compose [--seed 1] [--count 12] [--out recipes.json]
// node tools/human-compose.mjs select --pick body.female --pick skin.tan ... [--colour outer=Rust] [--tier outer=Rare] [--wear outer=0.2] [--out file]
// node tools/human-compose.mjs stats [--count 1000]
// node tools/human-compose.mjs parts [--check]
// The recipes file is rendered by tools/gen/characters/human_people.py --recipes. No dependencies.
import {createHash} from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {ARMOUR_SLOTS, PART_ORDER, buildParts, fill, headName, meshOf, partId, renderParts, slotPieces, styleOf} from './kit-parts.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const readJson = file => JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8'));

export function load(file = 'assets/characters/human-people.manifest.json') {
  const manifest = readJson(file);
  return {manifest, spec: readJson(manifest.spec), baseSpec: readJson(manifest.baseSpec)};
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

export {ARMOUR_SLOTS};

// The one rule function of compose and select. `choose(slot, options, weightOf)` decides every slot; the order of
// the calls is the draw order of a seed, so changing it changes every composed person.
function assemble(choose, colourOf, {manifest, spec}, {fit, armour = [], seeded = false}) {
  const {names, cultureGroups} = manifest;
  const culture = choose('culture', Object.keys(cultureGroups), o => cultureGroups[o].weight, [], 'lowfolk');
  const group = cultureGroups[culture].slots;
  const claimed = slot => Object.values(cultureGroups).flatMap(g => g.slots?.[slot] ?? []).filter(o => o !== 'none' && !manifest.sharedOptions[slot]?.includes(o));
  // What a culture may wear in a slot: its own options; lowfolk wears everything no culture claims.
  // Picked armour narrows the other slots (excludes, tops, footwear); armour and injury reject single options; pickOnly
  // options never enter a seeded draw.
  const worn = {};
  const rejects = () => Object.entries(worn).flatMap(([s, o]) => manifest[s][o].rejects ?? []);
  const options = slot => {
    const defs = Object.entries(worn).map(([s, o]) => manifest[s][o]);
    if (defs.some(d => d.excludes?.includes(slot))) return ['none'];
    const own = group ? group[slot] ?? ['none'] : Object.keys(manifest[slot]).filter(o => !claimed(slot).includes(o));
    const only = defs.map(d => (slot === 'top' ? d.tops : slot === 'footwear' ? d.footwear : undefined)).filter(Boolean);
    const rejected = [...manifest.injury[injury].rejects ?? [], ...rejects()];
    // One armour style per person (helmets and sabatons included), and only on the families it is built for.
    const wornStyle = Object.entries(worn).map(([s, o]) => styleOf(manifest, s, o)).find(Boolean);
    const styleFits = style => !style || (manifest.armourStyles[style].families.includes(family) && (!wornStyle || style === wornStyle));
    return own.filter(o => styleFits(styleOf(manifest, slot, o)) && !(seeded && manifest[slot][o]?.pickOnly) && only.every(list => list.includes(o)) && !rejected.includes(`${slot}.${o}`));
  };
  const body = choose('body', Object.keys(manifest.bodies));
  const {family, headKind} = manifest.bodies[body];
  const tone = choose('skin', manifest.skin);
  const hairColour = choose('hairColour', manifest.hairColour);
  const allowed = name => {
    const injury = manifest.injury[name];
    return (!injury.headKinds || injury.headKinds.includes(headKind)) && (!injury.families || injury.families.includes(family));
  };
  const injury = choose('injury', Object.keys(manifest.injury).filter(allowed), o => manifest.injury[o].weight ?? 1);
  const s = {injury};
  for (const slot of armour) {
    const chosen = choose(slot, options(slot));
    if (chosen !== 'none') worn[slot] = s[slot] = chosen;
  }
  const headgear = manifest.headgear?.[s.headgear];
  s.top = choose('top', options('top'));
  s.outer = choose('outer', options('outer').filter(o => !manifest.outer[o]?.tops || manifest.outer[o].tops.includes(s.top)));
  const outerDef = manifest.outer[s.outer] ?? {};
  s.sleeves = outerDef.replacesSleeves ? 'outer' : choose('sleeves', Object.keys(manifest.sleeves[s.top]));
  s.arms = outerDef.blocks?.includes('arms') ? 'none' : choose('arms', options('arms'));
  for (const slot of ['legwear', 'legwraps', 'overlay', 'hat', 'mask', 'footwear', 'belt', 'pouch']) s[slot] = choose(slot, options(slot));

  const injuryDef = manifest.injury[injury];
  s.face = injuryDef.face ?? choose('face', manifest.face[headKind]);
  // Under an open hat or headscarf the chosen style is replaced by its under-hat piece (never dropped for budget).
  const underHat = manifest.hat[s.hat]?.underHat;
  s.hair = manifest.hat[s.hat]?.hidesHair || headgear?.hidesHair ? 'none' : choose('hair', manifest.hairStyle[headKind], undefined, underHat ? Object.keys(manifest.underHat[headKind]) : []);
  if (underHat && !Object.hasOwn(manifest.underHat[headKind], s.hair)) {
    const under = Object.entries(manifest.underHat[headKind]).find(([, styles]) => styles.includes(s.hair));
    if (!under) throw new Error(`no under-hat piece for ${headKind}/${s.hair}`);
    s.hair = under[0];
  }
  // A face with a beard of its own excludes a beard, a mask covers one.
  s.beard = manifest.mask[s.mask]?.hidesBeard || headgear?.hidesBeard || manifest.faceExcludes[s.face]?.includes('beard') ? 'none' : choose('beard', manifest.beard[headKind].filter(b => !rejects().includes(`beard.${b}`)));

  const colour = (slot, option) => {
    const rule = slot === 'legwear' ? manifest.dye.legwear[option] ?? manifest.dye.legwear : manifest.dye[slot][option];
    if (!rule) return null;
    // Under picked armour, clothes without a colour of their own take the loadout's.
    const fallback = Object.keys(worn).length ? manifest.armourColours[slot] : undefined;
    const picked = colourOf(slot, rule.colours) ?? (rule.colours.includes(fallback) ? fallback : null);
    return picked && {material: fill(names.dye, {name: rule.material}), colour: fill(names.dye, {name: picked})};
  };
  const dyes = {};
  for (const slot of ['top', 'legwear', 'outer', 'hat', 'mask']) dyes[slot] = colour(slot, s[slot]);

  const swaps = [headName(manifest, s.face, headKind), ...injuryDef.swaps ?? []];
  if (manifest.bodySwapFamilies.includes(family)) {
    swaps.push(...PART_ORDER.filter(p => p !== 'Head' && !/(Hand|Foot)$/.test(p)).map(p => fill(names.bodyPart, {part: p, family})));
  }

  const build = () => {
    const dye = {};
    const addons = [...manifest.familyAddons[family] ?? [], ...injuryDef.addons ?? []];
    const add = (slot, dyeSlot = slot) => {
      for (const {piece, mesh} of slotPieces({manifest, spec}, slot, s, family, headKind)) {
        if (piece && injuryDef.removes?.includes(piece)) continue;
        if (!mesh) throw new Error(`${piece} has no mesh for ${family}/${headKind}`);
        addons.push(mesh);
        if (dyes[dyeSlot] && dyes[dyeSlot].material !== dyes[dyeSlot].colour) dye[mesh] = {[dyes[dyeSlot].material]: dyes[dyeSlot].colour};
      }
    };
    add('top');
    add('sleeves', 'top');
    for (const slot of ['legwear', 'legwraps', 'overlay', 'outer', 'arms', 'footwear', 'belt', 'pouch', 'hat', 'mask', ...Object.keys(worn), 'injury', 'hair', 'beard']) add(slot);
    return {addons, dye};
  };
  const triangles = addons => {
    const parts = Object.fromEntries(PART_ORDER.map(p => [p, p === 'Head' ? names.baseHead : fill(names.baseLimb, {part: p})]));
    const hosts = Object.fromEntries(spec.meshes.map(m => [m.name, m.r15Part]));
    for (const swap of swaps) parts[hosts[swap] ?? swap.split('_').find(w => PART_ORDER.includes(w))] = swap;
    return [...Object.values(parts), ...addons].reduce((sum, name) => {
      if (!Number.isFinite(spec.triangles[name])) throw new Error(`no triangle count for ${name}`);
      return sum + spec.triangles[name];
    }, 0);
  };

  // Over budget: drop the optional pieces, one after the other (seeded people only; explicit picks are rejected).
  let built = build();
  for (const drop of fit && !group ? manifest.dropOrder : []) { // culture clothes are never dropped
    if (triangles(built.addons) <= manifest.maxTriangles) break;
    if (drop.from !== undefined && s[drop.slot] !== drop.from) continue;
    s[drop.slot] = drop.to;
    Object.assign(s, drop.set);
    if (drop.from !== undefined) dyes[drop.slot] = null;
    built = build();
  }
  const {face, hair, beard, top, sleeves, legwear, legwraps, overlay, outer, arms, hat, mask, footwear, belt, pouch} = s;
  return {
    culture, body, family, headKind, tone, hairColour,
    slots: {face, injury, hair, beard, top, sleeves, legwear, legwraps, overlay, outer, arms, hat, mask, footwear, belt, pouch, ...worn},
    swaps, addons: built.addons, dye: built.dye, triangles: triangles(built.addons),
  };
}

function withinLimit({triangles}, {maxTriangles}) {
  if (triangles > maxTriangles) throw new Error(`over the triangle limit of ${maxTriangles}`);
}

export function compose(seed, data = load()) {
  const {manifest} = data;
  // One stream per slot: a change to one slot's options leaves the draws of the others alone.
  const stream = name => prng(createHash('sha256').update(`${seed}:${name}`).digest().readUInt32LE(0));
  let role = pick(stream('role'), Object.keys(manifest.roles), r => manifest.roles[r].weight);
  const weightKey = slot => (slot === 'hair' ? 'hairStyle' : slot);
  let plain = false;
  const choose = (slot, options, fallback = () => 1) => {
    const chosen = pick(stream(slot), options, o => (plain && slot !== 'injury' ? undefined : manifest.roles[role].weights[weightKey(slot)]?.[o]) ?? fallback(o));
    if (slot === 'culture' && chosen !== 'lowfolk') [role, plain] = ['commoner', true]; // roles are a lowfolk matter
    return chosen;
  };
  const person = assemble(choose, (slot, colours) => pick(stream(`colour.${slot}`), colours), data, {fit: true, seeded: true});
  withinLimit(person, manifest);
  return {recipeVersion: manifest.recipeVersion, id: `person-${seed}`, seed, role, ...person};
}

const PICK_SLOTS = ['culture', 'legwraps', 'overlay', 'body', 'skin', 'hairColour', 'injury', 'top', 'outer', 'sleeves', 'arms', 'legwear', 'hat', 'mask', 'footwear', 'belt', 'pouch', 'face', 'hair', 'beard', ...ARMOUR_SLOTS];

// A person from explicit part ids ("slot.option", sleeves "sleeves.<top>-<option>"). A slot without a pick is "none"
// or its only option. Anything a rule would change is rejected, never silently dropped. Tier and wear are planned
// (not rendered, unverified in Studio). Only NPC recipes carry wear; a player's is wearFromDurability().
export function select({picks = [], colours = {}, tier = {}, wear = {}, kind = 'npc', id = 'selected'} = {}, data = load()) {
  const {manifest} = data;
  const chosen = {};
  for (const part of picks) {
    const dot = part.indexOf('.'), slot = part.slice(0, dot);
    if (dot < 0 || !PICK_SLOTS.includes(slot)) throw new Error(`unknown part ${part}`);
    if (Object.hasOwn(chosen, slot)) throw new Error(`two picks for ${slot}`);
    chosen[slot] = part.slice(dot + 1);
  }
  let sleeveTop;
  if (chosen.sleeves !== undefined && chosen.sleeves !== 'none') {
    sleeveTop = Object.keys(manifest.sleeves).find(t => chosen.sleeves.startsWith(`${t}-`));
    if (!sleeveTop) throw new Error(`unknown part sleeves.${chosen.sleeves}`);
    chosen.sleeves = chosen.sleeves.slice(sleeveTop.length + 1);
  }
  const choose = (slot, options, weightOf, extra = [], fallback) => {
    const want = chosen[slot] ?? fallback;
    if (want !== undefined) {
      const dropped = want === 'none' && manifest.dropOrder.some(d => d.slot === slot && d.to === want);
      if (dropped || options.includes(want) || extra.includes(want)) return want;
      throw new Error(`${slot}.${want} is not allowed here`);
    }
    if (options.includes('none')) return 'none';
    if (options.length === 1) return options[0];
    throw new Error(`pick required for ${slot}`);
  };
  const dyed = new Set();
  const colourOf = (slot, allowed) => {
    const want = colours[slot];
    if (want === undefined) return null;
    if (!allowed.includes(want)) throw new Error(`colour ${want} is not allowed for ${slot}`);
    dyed.add(slot);
    return want;
  };
  const person = assemble(choose, colourOf, data, {fit: false, armour: ARMOUR_SLOTS.filter(s => chosen[s] !== undefined)});
  const {slots} = person;
  if (sleeveTop && sleeveTop !== slots.top) throw new Error(`sleeves.${sleeveTop}-${chosen.sleeves} requires top.${sleeveTop}`);
  for (const [slot, want] of Object.entries(chosen)) {
    const got = {culture: person.culture, body: person.body, skin: person.tone, hairColour: person.hairColour}[slot] ?? slots[slot] ?? 'none';
    const replaced = slot === 'hair' && manifest.underHat[person.headKind][got]?.includes(want);
    if (got !== want && !replaced) throw new Error(`${slot}.${want} is ruled out by the other picks`);
  }
  for (const slot of Object.keys(colours)) if (!dyed.has(slot)) throw new Error(`no recolour for ${slot}`);
  withinLimit(person, manifest);

  const parts = Object.fromEntries(buildParts(data).parts.map(p => [p.id, p]));
  const partOf = slot => Object.hasOwn(slots, slot) && parts[partId(slot, slots[slot], slots)];
  for (const [slot, name] of Object.entries(tier)) {
    if (!Object.hasOwn(manifest.rarities, name)) throw new Error(`unknown rarity ${name}`);
    if (!partOf(slot) || !partOf(slot).tiers.includes(name)) throw new Error(`no tier ${name} for ${slot}`);
  }
  if (kind !== 'npc' && kind !== 'player') throw new Error(`unknown kind ${kind}`);
  if (kind === 'player' && Object.keys(wear).length) throw new Error('player wear is derived from durability, not stored');
  for (const [slot, value] of Object.entries(wear)) {
    if (!partOf(slot)) throw new Error(`no part to wear in ${slot}`);
    if (!(Number.isFinite(value) && value >= 0 && value <= 1)) throw new Error(`wear of ${slot} must be within 0..1`);
  }
  return {
    recipeVersion: manifest.recipeVersion, id, ...person,
    ...Object.keys(tier).length ? {tier: {...tier}} : {},
    ...Object.keys(wear).length ? {wear: {...wear}} : {},
  };
}

// The select() input that rebuilds a recipe (seed, role and id are not part of it).
export function picksOf(recipe, data = load()) {
  const {manifest} = data;
  const {slots} = recipe;
  const picks = [`culture.${recipe.culture}`, `body.${recipe.body}`, `skin.${recipe.tone}`, `hairColour.${recipe.hairColour}`,
    ...Object.entries(slots).filter(([slot, o]) => !(slot === 'sleeves' && o === 'outer')).map(([slot, o]) => partId(slot, o, slots))];
  const colours = {};
  for (const slot of ['top', 'legwear', 'outer', 'hat', 'mask']) {
    for (const {mesh} of slotPieces(data, slot, slots, recipe.family, recipe.headKind)) {
      const value = Object.values(recipe.dye[mesh] ?? {})[0];
      if (value) colours[slot] = value.slice(fill(manifest.names.dye, {name: ''}).length);
    }
  }
  return {picks, colours, ...recipe.tier ? {tier: recipe.tier} : {}, ...recipe.wear ? {wear: recipe.wear} : {}};
}

// 0 = new, 1 = broken. For player presentation only: derived each time, never stored.
export function wearFromDurability(durability, maxDurability) {
  if (!(Number.isFinite(durability) && Number.isFinite(maxDurability) && maxDurability > 0)) throw new Error('invalid durability');
  return Math.min(1, Math.max(0, 1 - durability / maxDurability));
}

// What can be told apart by looking: hidden slots are left out (hair and beard are already "none" under
// headwear and mask; a mask covers nose and mouth, a hood the ears).
export function signature(person) {
  const {hat, mask, hair, beard} = person.slots;
  let face = person.slots.face;
  if (mask !== 'none' && ['stubble', 'beard', 'broken-nose', 'missing-tooth'].includes(face)) face = 'plain';
  if (hat === 'hood' && face === 'missing-ear') face = 'plain';
  // The first swap is always the head.
  const shape = [person.body, ...[`head ${person.headKind} ${face}`, ...person.swaps.slice(1), ...person.addons].sort()];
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
  const repeated = {pick: [], colour: [], tier: [], wear: []};
  for (let i = 0; i < args.length; i += 2) {
    const key = args[i].replace(/^--/, '');
    if (key === 'check') { options.check = true; i -= 1; continue; }
    if (args[i + 1] === undefined) throw new Error(`${args[i]} takes a value`);
    if (Object.hasOwn(repeated, key)) repeated[key].push(args[i + 1]);
    else options[key] = args[i + 1];
  }
  if (command === 'stats') return console.log(JSON.stringify(stats(Number(options.count)), null, 2));
  const emit = recipes => {
    const text = `${JSON.stringify({recipes}, null, 2)}\n`;
    if (options.out) fs.writeFileSync(options.out, text);
    else process.stdout.write(text);
  };
  if (command === 'compose') {
    const data = load();
    return emit(Array.from({length: Number(options.count)}, (_, i) => compose(Number(options.seed) + i, data)));
  }
  if (command === 'select') {
    const pairs = (list, value = v => v) => Object.fromEntries(list.map(p => { const [k, v] = p.split('='); return [k, value(v)]; }));
    return emit([select({picks: repeated.pick, colours: pairs(repeated.colour), tier: pairs(repeated.tier), wear: pairs(repeated.wear, v => (v ? Number(v) : NaN)), kind: options.kind})]);
  }
  if (command === 'parts') {
    const data = load(), file = path.join(ROOT, data.manifest.partsFile), text = renderParts(data);
    if (!options.check) return fs.writeFileSync(file, text);
    if (fs.existsSync(file) && fs.readFileSync(file, 'utf8').replace(/\r\n/g, '\n') === text) return console.log(`${data.manifest.partsFile} is current`);
    console.error(`${data.manifest.partsFile} is stale: run node tools/human-compose.mjs parts`);
    process.exitCode = 1;
    return;
  }
  console.error('usage: human-compose.mjs compose [--seed n] [--count n] [--out file] | select --pick slot.option ... | stats [--count n] | parts [--check]');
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
