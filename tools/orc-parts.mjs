// Parts file of the orc variant kit, in the shared part shape (docs/CHARACTER-VARIANTS.md, "Part schema").
// Reads assets/characters/orc-variants.manifest.json and the orc spec; counts and triangles come from the spec.
// node tools/orc-parts.mjs [--check]     No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {MATERIAL_SLOTS} from './kit-parts.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const MANIFEST = 'assets/characters/orc-variants.manifest.json';
const uniq = list => [...new Set(list)];

export function load(root = ROOT) {
  const manifest = JSON.parse(fs.readFileSync(path.join(root, MANIFEST), 'utf8'));
  return {manifest, spec: JSON.parse(fs.readFileSync(path.join(root, manifest.spec), 'utf8'))};
}

// Spec styles without any module are not built: they never appear in the parts file.
export const unbuiltStyles = spec => {
  const used = new Set(spec.modules.map(m => m.style));
  return Object.keys(spec.styles).filter(style => !used.has(style));
};

export function buildOrcParts({manifest, spec}) {
  const bad = message => { throw new Error(`orc parts: ${message}`); };
  // Every material of every module must be mapped, even where the part takes no tiers.
  const slotOfMaterial = name => {
    if (!Object.hasOwn(manifest.materialSlots, name)) bad(`unmapped material ${name}`);
    const slot = manifest.materialSlots[name];
    if (slot !== null && !MATERIAL_SLOTS.includes(slot)) bad(`${name}: unknown material slot ${slot}`);
    return slot;
  };
  spec.modules.forEach(m => m.materials.forEach(slotOfMaterial));

  const composerSlot = specSlot => manifest.slotOf[specSlot] ?? bad(`unmapped spec slot ${specSlot}`);
  const vocabulary = new Set(['body', ...Object.values(manifest.slotOf)]);

  // Body types of a body module: the body types its fitted garments exist for, else the recipes using it.
  const fittedTypes = (r15Part, style) => uniq(spec.modules.filter(m => m.kind !== 'body' && m.r15Part === r15Part && m.bodyStyle === style).map(m => m.fittedForBodyType));
  const recipeTypes = (r15Part, style) => uniq(spec.recipes.filter(r => r.bodyStyles[r15Part] === style).map(r => r.bodyType));
  const bodyTypesOf = m => {
    const types = fittedTypes(m.r15Part, m.style);
    return types.length ? types : recipeTypes(m.r15Part, m.style);
  };

  const groups = new Map();
  for (const m of spec.modules) {
    const body = m.kind === 'body';
    const def = body ? null : spec.styles[m.style] ?? bad(`${m.id}: unknown style`);
    const specSlots = body ? [] : Object.values(def.parts).map(p => p.slot);
    const own = body ? 'body' : composerSlot(specSlots[0]);
    const id = `${own}.${m.style}`;
    if (!groups.has(id)) {
      const extra = body ? [] : uniq([...specSlots.map(composerSlot), ...def.excludesSlots.map(composerSlot)]).filter(s => s !== own);
      groups.set(id, {id, slot: own, excludes: extra.map(s => `slot:${s}`), modules: []});
    }
    groups.get(id).modules.push(m);
  }

  const noTier = new Set(manifest.noTierSlots);
  // Sex is style intent: only body parts of a female body style are "female"; every other part is "any" and its
  // meshes (fitted per body type and style) decide where it exists.
  const sexOf = (g, styles) => (g.slot === 'body' && styles.every(style => manifest.sexOfBodyStyle[style] === 'female') ? 'female' : 'any');
  const parts = [...groups.values()].map(g => {
    const body = g.slot === 'body';
    const meshes = g.modules.map(m => {
      const slots = noTier.has(g.slot) ? [] : uniq(m.materials.map(slotOfMaterial).filter(Boolean));
      return {mesh: m.id, r15Part: m.r15Part, bodyType: m.fittedForBodyType ?? '*', bodyStyle: body ? m.style : m.bodyStyle ?? '*', triangles: m.triangles, ...slots.length ? {materialSlots: slots} : {}};
    });
    const families = uniq(g.modules.flatMap(m => (body ? bodyTypesOf(m) : [m.fittedForBodyType])));
    if (!families.length || families.includes(null) || families.includes(undefined)) bad(`${g.id}: no body type`);
    const materials = uniq(meshes.flatMap(m => m.materialSlots ?? []));
    return {
      id: g.id, race: manifest.race, sex: sexOf(g, uniq(g.modules.map(m => (body ? m.style : m.bodyStyle ?? '*')))), bodyFamily: families, slot: g.slot,
      cultures: manifest.cultures.parts[g.id] ?? manifest.cultures.default, tags: manifest.tags[g.id] ?? [],
      requires: [], excludes: g.excludes, status: 'built',
      ...materials.length ? {materialSlots: materials} : {}, tiers: materials.length ? Object.keys(manifest.rarities) : [],
      ...manifest.itemIds[g.id] ? {itemId: manifest.itemIds[g.id]} : {},
      meshes,
    };
  });

  const ids = new Set(parts.map(p => p.id));
  for (const table of [manifest.cultures.parts, manifest.tags, manifest.itemIds]) {
    for (const key of Object.keys(table)) if (!ids.has(key)) bad(`manifest names unknown part ${key}`);
  }
  for (const p of parts) for (const e of p.excludes) if (!vocabulary.has(e.slice(5))) bad(`${p.id}: unknown slot ${e}`);
  if (spec.budgets.maxCharacterTriangles !== manifest.maxTriangles) bad('maxTriangles differs from the spec budget');
  return {
    generatedBy: 'node tools/orc-parts.mjs', kit: manifest.kit, race: manifest.race, maxTriangles: manifest.maxTriangles,
    skinTones: Object.keys(spec.skinTones), tierMaterialSets: manifest.rarities, parts,
  };
}

export const renderOrcParts = data => {
  const {parts, ...kit} = buildOrcParts(data);
  const head = JSON.stringify(kit, null, 2).slice(0, -2);
  return `${head},\n  "parts": [\n${parts.map(p => `    ${JSON.stringify(p)}`).join(',\n')}\n  ]\n}\n`;
};

function main(args) {
  const data = load();
  const text = renderOrcParts(data);
  const file = path.join(ROOT, data.manifest.partsFile);
  if (args.includes('--check')) {
    if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
      console.error(`${data.manifest.partsFile} is stale: run node tools/orc-parts.mjs`);
      process.exitCode = 1;
    }
    return;
  }
  fs.writeFileSync(file, text);
  console.log(`wrote ${data.manifest.partsFile}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try { main(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exitCode = 1; }
}
