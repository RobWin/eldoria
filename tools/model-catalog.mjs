#!/usr/bin/env node
// Model catalogue: merges hand-written sidecars (assets/catalog/models) with the specs (assets/specs) and the
// vegetation scatter guide. Usage guide: docs/MODEL-CATALOG.md. No dependencies.
import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import {seed, BUILT_WITHOUT_ARSENAL_ID} from './model-catalog-seed.mjs';

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const STUD_M = 0.28;
export const CATEGORIES = ['vegetation', 'rock', 'terrain', 'structure', 'prop', 'weapon', 'ammunition', 'accessory', 'character-kit', 'character-body', 'creature'];
export const STATUSES = ['planned', 'built', 'uploaded', 'placed'];
export const ID_TYPES = ['Model', 'Mesh', 'Image'];
export const ID_STATES = ['current', 'superseded'];
// Playable peoples. Enemy peoples (goblin, bandit, undead, ogre) and legendary are tags, never realms.
export const REALMS = ['human', 'elf', 'dwarf', 'orc'];
const REALM_WORDS = {human: 'human', elf: 'elf', elven: 'elf', dwarf: 'dwarf', dwarven: 'dwarf', orc: 'orc'};
// Spellings folded into one tag, for stored and queried tags alike.
export const TAG_ALIASES = {trees: 'tree', shrubs: 'shrub', flowers: 'flower', roots: 'root', thorns: 'thorn', rocks: 'rock', bandits: 'bandit', ruins: 'ruin', props: 'prop', elven: 'elf', dwarven: 'dwarf'};
const canonicalTag = t => Object.hasOwn(TAG_ALIASES, t) ? TAG_ALIASES[t] : t;
export const EXCLUDED_SPECS = ['demo-crate', 'r15-reference-rig', 'env-veg-scatter-guide', 'ui-icons'];
// Weapon specs that carry no size field at all; every other weapon spec must have one.
const NO_DIMENSIONS = ['eldoria-weapon-longsword-v2-textured'];
const SIDECAR_KEYS = ['id', 'summary', 'category', 'realms', 'tags', 'ids', 'supersededBy', 'placement', 'usage', 'planned', 'specMissing', 'arsenalId', 'unmergedBranch', 'placed', 'importCorrection', 'notes', 'parts'];
const PLACEMENT_KEYS = ['ground', 'maxSlopeDeg', 'clearanceStuds', 'goesWith', 'avoidWith', 'density'];
const RACE_BY_LETTER = {H: 'human', E: 'elf', D: 'dwarf', O: 'orc'};
const PEOPLE_BY_LETTER = {...RACE_BY_LETTER, G: 'goblin', B: 'bandit', U: 'undead', T: 'ogre', L: 'legendary'};
const KIT_REALMS = {'greenvale-kit': 'human', 'ashlands-kit': 'orc', 'ironpeak-kit': 'dwarf', 'silverwood-kit': 'elf'};

const readJson = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const jsonFiles = dir => fs.existsSync(dir) ? fs.readdirSync(dir).filter(f => f.endsWith('.json')).sort() : [];
const round = n => Math.round(n * 1000) / 1000;
const size = (w, d, h, source) => ({widthStuds: w === null ? null : round(w), depthStuds: d === null ? null : round(d), heightStuds: h === null ? null : round(h), source});
const unknownSize = () => size(null, null, null, 'unknown');
const fromMetres = (v, source) => size(v[0] / STUD_M, v[1] / STUD_M, v[2] / STUD_M, `${source} (metres / ${STUD_M})`);
const isVec = v => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite);

function weaponSize(j) {
  if (isVec(j.dimensionsStuds)) return size(...j.dimensionsStuds, 'spec dimensionsStuds, build frame Blender Z-up');
  if (isVec(j.bbox?.sizeM)) return fromMetres(j.bbox.sizeM, 'spec bbox.sizeM, build frame Blender Z-up');
  const m = j.measure;
  if (isVec(m?.bboxMin) && isVec(m?.bboxMax)) return fromMetres(m.bboxMax.map((v, i) => v - m.bboxMin[i]), 'spec measure bbox, build frame Blender Z-up');
  const fbx = j.exports?.vertexColourFbx?.check;
  if (isVec(fbx?.rawBboxMinCm) && isVec(fbx?.rawBboxMaxCm)) return fromMetres(fbx.rawBboxMaxCm.map((v, i) => (v - fbx.rawBboxMinCm[i]) / 100), 'spec FBX raw bbox, export frame');
  // `dimensions` carries no unit; it is read as metres only when its longest side equals the stated length.
  if (isVec(j.dimensions) && Math.abs(Math.max(...j.dimensions) - j.length?.metres) < 0.01) return fromMetres(j.dimensions, 'spec dimensions, build frame Blender Z-up');
  if (NO_DIMENSIONS.includes(j.id)) return unknownSize();
  throw new Error(`${j.id}: weapon spec has no known size field`);
}

// Blender forward axis if the spec names one, else the Roblox-axes front from its units or frame text.
const frontOf = j => {
  if (j.forwardAxisBlender) return `${j.forwardAxisBlender} in Blender`;
  const axis = /front (-?[XYZ])/.exec(`${j.units?.specs ?? ''} ${typeof j.frame === 'string' ? j.frame : ''}`)?.[1];
  return axis ? `${axis} in Roblox axes` : 'unknown';
};
// part sizes are already in Roblox axes (X wide, Y up, Z depth)
const r15Piece = (name, s) => ({name, size: size(s[0], s[2], s[1], 'spec sizeStuds, Roblox axes')});

// One adapter per spec shape. Returns {specId: record}. Unknown shapes throw.
export function adaptSpec(name, j) {
  if (j.kit && Array.isArray(j.assets)) {
    if (!/1 Blender unit = 1 m/.test(j.units)) throw new Error(`${name}: kit units not recognised: ${j.units}`);
    const module = /module 16 studs/.test(j.units) ? '16 studs' : null;
    return Object.fromEntries(j.assets.map(a => {
      if (!/^(ENV|GEAR|ITEM)-\d+$/.test(a.id) || !isVec(a.dimensions)) throw new Error(`${name}: unknown kit entry ${a.id}`);
      return [a.id, {
        spec: `assets/specs/${name}.json`, nameText: a.name, summary: a.notes ? `${a.name}. ${a.notes}` : a.name, summarySource: a.notes ? 'spec name+notes' : 'spec name',
        realms: KIT_REALMS[name] ? [KIT_REALMS[name]] : [], tags: [...a.kind === 'ENV' ? [] : [a.kind.toLowerCase()], name],
        size: fromMetres(a.dimensions, 'kit dimensions, Blender Z-up'),
        front: /front -Y/.test(j.units) ? '-Y in Blender' : 'unknown', pivot: a.origin ?? 'unknown', collision: a.collision ?? 'unknown',
        modules: module ? {gridModule: module} : 'unknown',
      }];
    }));
  }
  const id = name;
  const base = {spec: `assets/specs/${name}.json`, nameText: [j.name, j.race, j.realm].filter(Boolean).join(' '), summary: j.description ?? j.name ?? null, summarySource: j.description ? 'spec description' : j.name ? 'spec name' : 'none', realms: [], tags: [], front: 'unknown', pivot: 'unknown', collision: 'unknown', modules: 'unknown'};
  if (j.id !== id) throw new Error(`${name}: unknown spec shape (no matching id field)`);
  if (j.category === 'environment' && isVec(j.dimensions) && /^studs/.test(j.units) && Array.isArray(j.modules)) {
    const realm = j.realm ?? (id.startsWith('env-greenvale-') ? 'human' : id.startsWith('env-ashlands-') ? 'orc' : null);
    return {[id]: {...base, realms: realm ? [realm] : [], tags: [j.subcategory].filter(Boolean),
      size: size(...j.dimensions, 'spec dimensions in studs, Blender Z-up'), front: j.front ?? 'unknown', pivot: j.pivot ?? 'unknown',
      collision: j.collision ? {export: j.collision.export, note: j.collision.note} : 'unknown',
      modules: j.modules.map(m => ({name: m.name, cellModules: m.cell_modules ?? null, extentStuds: m.extentStuds ?? null}))}};
  }
  if (j.kind === 'WEAPON' || j.kind === 'ACCESSORY') {
    const letter = /^[A-Z]/.exec(j.arsenalId ?? '')?.[0];
    const length = j.lengthStuds ?? j.length?.studs ?? j.measure?.lengthStuds ?? j.arsenalLengthStuds ?? j.designLengthStuds ?? null;
    const unscaled = j.expectedMeshSize?.unscaledImportWouldBeStuds ?? j.expectedMeshSizeStuds?.unscaledImportWouldBeStuds;
    return {[id]: {...base, ...(letter ? {arsenalId: j.arsenalId} : {}), realms: RACE_BY_LETTER[letter] ? [RACE_BY_LETTER[letter]] : [],
      tags: [j.weaponType, PEOPLE_BY_LETTER[letter], j.kind.toLowerCase()].filter(Boolean),
      size: weaponSize(j), lengthStuds: length, pivot: j.origin ?? 'unknown',
      front: j.orientation?.status ?? 'unknown',
      ...(unscaled ? {importNote: {unscaledImportWouldBeStuds: unscaled}} : {})}};
  }
  if (j.category === 'character-accessory-kit' && Array.isArray(j.accessories)) {
    return {[id]: {...base, realms: j.race ? [String(j.race).toLowerCase()] : [], tags: j.sets ? Object.keys(j.sets) : [], size: unknownSize(),
      front: frontOf(j), pivot: 'per piece: R15 attachment',
      pieces: j.accessories.map(a => ({name: a.name, attachment: a.attachment, bodyPart: a.bodyPart, size: size(...a.dimensionsStuds, 'spec dimensionsStuds, Blender Z-up')}))}};
  }
  if (j.category === 'character-body' && (Array.isArray(j.parts) || Array.isArray(j.meshes))) {
    return {[id]: {...base, realms: j.race ? [String(j.race).toLowerCase()] : [], tags: ['r15-body'], size: unknownSize(),
      front: frontOf(j), pivot: j.meshOrigin ?? 'unknown',
      pieces: (j.parts ?? j.meshes).map(p => r15Piece(p.name && j.meshes ? p.name : p.r15Part, p.sizeStuds))}};
  }
  if (j.category === 'character-clothing' && Array.isArray(j.pieces)) {
    // Enemy peoples are tags, never realms: clothing of the bandits has none although the body is human.
    return {[id]: {...base, realms: j.race && !/bandit/.test(id) ? [String(j.race).toLowerCase()] : [], tags: ['clothing'], size: unknownSize(),
      front: frontOf(j), pivot: 'per piece: host R15 part', pieces: j.pieces.map(p => r15Piece(p.name, p.sizeStuds))}};
  }
  if (j.category === 'character-variants' && Array.isArray(j.modules) && Array.isArray(j.recipes)) {
    // Modules differ per body type and recipe, so the record lists the assembled variants, not 300 meshes.
    return {[id]: {...base, realms: j.race ? [String(j.race).toLowerCase()] : [], tags: ['variants', ...j.recipes.some(r => r.role === 'hero') ? ['hero'] : []], size: unknownSize(),
      front: frontOf(j), pivot: j.meshOrigin ?? 'unknown', pieces: j.recipes.map(r => ({name: r.id}))}};
  }
  if (j.category === 'creature' && Array.isArray(j.parts)) {
    const b = j.bboxStuds?.size; // Roblox axes: y is up
    const box = isVec(b) ? size(b[0], b[2], b[1], 'spec bboxStuds, Roblox axes')
      : Number.isFinite(j.heightStuds) ? size(null, null, j.heightStuds, 'spec heightStuds') : null;
    if (!box) throw new Error(`${name}: creature spec has no known size field`);
    return {[id]: {...base, summary: j.description ?? (j.creature ? `${j.creature} creature` : null), summarySource: j.description ? 'spec description' : j.creature ? 'spec creature' : 'none',
      tags: [j.creature?.toLowerCase()].filter(Boolean), size: box, front: j.units?.robloxAxes ?? 'unknown', pivot: j.meshTransforms ?? 'unknown',
      collision: j.rootBox ? {rootBox: j.rootBox} : 'unknown', pieces: j.parts.map(p => ({name: p.name}))}};
  }
  throw new Error(`${name}: unknown spec shape`);
}

// With `skipped` (a Set), a spec of unknown shape is warned about and its ids collected instead of throwing.
export function loadSpecs(root = ROOT, skipped) {
  const dir = path.join(root, 'assets', 'specs'), out = {};
  for (const file of jsonFiles(dir)) {
    const name = file.slice(0, -5);
    if (EXCLUDED_SPECS.includes(name) || name.endsWith('-attachments')) continue;
    const json = readJson(path.join(dir, file));
    let records;
    try {
      records = adaptSpec(name, json);
    } catch (error) {
      if (!skipped) throw new Error(`assets/specs/${file}: ${error.message}`, {cause: error});
      console.warn(`warning: skipped assets/specs/${file}: ${error.message}`);
      for (const id of [name, ...Array.isArray(json.assets) ? json.assets.map(a => a.id) : []]) skipped.add(id);
      continue;
    }
    for (const [id, record] of Object.entries(records)) {
      if (out[id]) throw new Error(`duplicate spec id ${id}`);
      out[id] = record;
    }
  }
  return out;
}

export const loadSidecars = (root = ROOT) => {
  const dir = path.join(root, 'assets', 'catalog', 'models');
  return jsonFiles(dir).map(f => ({file: f, data: readJson(path.join(dir, f))}));
};
export const loadBacklog = (root = ROOT) => readJson(path.join(root, 'assets', 'catalog', 'models-backlog.json'));
const loadGuide = root => readJson(path.join(root, 'assets', 'specs', 'env-veg-scatter-guide.json')).assets;

export function validateSidecar(s, file) {
  const errors = [], bad = m => errors.push(`${file}: ${m}`);
  const strings = v => Array.isArray(v) && v.every(x => typeof x === 'string' && x);
  for (const k of Object.keys(s)) if (!SIDECAR_KEYS.includes(k)) bad(`unknown key ${k}`);
  if (`${s.id}.json` !== file) bad('id does not match file name');
  if (s.summary !== null && !(typeof s.summary === 'string' && s.summary)) bad('summary must be a string or null');
  if (!CATEGORIES.includes(s.category)) bad(`category ${s.category}`);
  if (!strings(s.realms)) bad('realms must be a string array');
  if (!strings(s.tags)) bad('tags must be a string array');
  if (!Array.isArray(s.ids)) bad('ids must be an array');
  else for (const i of s.ids) {
    if (!ID_TYPES.includes(i.type) || !ID_STATES.includes(i.state) || !/^\d+$/.test(i.id)) bad(`bad id entry ${JSON.stringify(i)}`);
    for (const k of Object.keys(i)) if (!['type', 'id', 'state', 'name'].includes(k)) bad(`unknown id key ${k}`);
  }
  if (s.arsenalId !== undefined && !/^[HEDOGBUTL]\d\d$/.test(s.arsenalId)) bad('arsenalId must be an arsenal row');
  if (s.unmergedBranch !== undefined && !(s.specMissing && typeof s.unmergedBranch === 'string' && s.unmergedBranch)) bad('unmergedBranch needs specMissing and a branch name');
  if (s.placement) for (const k of Object.keys(s.placement)) if (!PLACEMENT_KEYS.includes(k)) bad(`unknown placement key ${k}`);
  if (s.usage) for (const k of Object.keys(s.usage)) if (!['weapons', 'characters'].includes(k)) bad(`unknown usage key ${k}`);
  if (s.placed && !(s.placed.place && /^\d{4}-\d{2}-\d{2}$/.test(s.placed.date) && s.placed.evidence)) bad('placed needs place, date, evidence');
  // Kits keep their parts in a generated file: the sidecar only points at it.
  if (s.parts !== undefined && !(/^assets\/characters\/[\w-]+\.parts\.json$/.test(s.parts) && fs.existsSync(path.join(ROOT, s.parts)))) bad('parts must name an existing assets/characters/*.parts.json');
  if (s.importCorrection && !(Number.isFinite(s.importCorrection.scale) && typeof s.importCorrection.verified === 'boolean')) bad('importCorrection needs scale and verified');
  return errors;
}

export function statusOf(sidecar, spec) {
  if (sidecar.placed?.evidence) return 'placed';
  if (sidecar.ids.some(i => i.state === 'current' && i.type !== 'Image')) return 'uploaded';
  return spec || sidecar.unmergedBranch ? 'built' : 'planned';
}

const nameTags = id => id.toLowerCase().split('-').filter(t => !/^(env|veg|eldoria|planned|[a-z]|[a-z]?\d+)$/.test(t));

// A weapon without a realm takes it from its arsenal row; without a row, from a playable people named in the id or spec.
function weaponRealms(id, arsenalId, spec) {
  const row = arsenalId ?? Object.keys(BUILT_WITHOUT_ARSENAL_ID).find(k => BUILT_WITHOUT_ARSENAL_ID[k] === id);
  if (row) return RACE_BY_LETTER[row[0]] ? [RACE_BY_LETTER[row[0]]] : [];
  const words = `${id} ${spec?.nameText ?? ''}`.toLowerCase().split(/[^a-z]+/);
  return [...new Set(words.filter(w => Object.hasOwn(REALM_WORDS, w)).map(w => REALM_WORDS[w]))];
}

// The orc kit is derived, never written into a sidecar: every env- model of the orc realm tagged toy (the older ashlands, surprise, orchouse and furniture families are not in it).
export const ORC_KIT_TAG = 'orc-kit';
const inOrcKit = (s, spec) => {
  const realms = s.realms.length ? s.realms : spec?.realms ?? [];
  const tags = [...s.tags, ...spec?.tags ?? []].map(canonicalTag);
  return s.id.startsWith('env-') && realms.includes('orc') && tags.includes('toy');
};

// Merge order: sidecar over spec over scatter guide.
export function buildCatalog(root = ROOT, {lenient = false} = {}) {
  const skipped = new Set(), specs = loadSpecs(root, lenient ? skipped : undefined), guide = loadGuide(root);
  const sidecars = loadSidecars(root);
  // A planned weapon and its new spec have different ids, so they are matched by arsenal row.
  for (const {file, data: s} of sidecars.filter(x => x.data.planned)) {
    const row = s.arsenalId ?? s.planned.arsenalId;
    const built = row && Object.keys(specs).find(id => id !== s.id && id.startsWith('eldoria-weapon-') && specs[id].arsenalId === row);
    if (built) throw new Error(`arsenal row ${row} has a spec (${built}): delete assets/catalog/models/${file}`);
  }
  return sidecars.filter(x => !skipped.has(x.data.id)).map(({file, data: s}) => {
    const errors = validateSidecar(s, file);
    if (errors.length) throw new Error(errors.join('\n'));
    const spec = specs[s.id], g = guide[s.id];
    if (!spec && !s.planned && !s.specMissing) throw new Error(`${s.id}: no spec, and neither planned nor specMissing`);
    if (spec && s.planned) throw new Error(`${s.id}: has a spec, remove planned`);
    const stale = spec ? ['specMissing', 'unmergedBranch'].filter(k => s[k] !== undefined) : [];
    if (stale.length) console.warn(`warning: ${s.id}: has a spec, ignoring ${stale.join(' and ')} in assets/catalog/models/${file}`);
    const guidePlacement = g && {ground: g.ground, maxSlopeDeg: g.maxSlopeDeg, clearanceStuds: g.minSpacingStuds, goesWith: g.clusterWith, density: {per100x100: g.densityPer100x100}};
    const summary = s.summary ?? spec?.summary ?? g?.notes ?? null;
    const arsenalId = s.arsenalId ?? s.planned?.arsenalId ?? spec?.arsenalId;
    let realms = s.realms.length ? s.realms : spec?.realms.length ? spec.realms : g?.realms ?? [];
    if (!realms.length && ['weapon', 'ammunition', 'accessory'].includes(s.category)) realms = weaponRealms(s.id, arsenalId, spec);
    return {
      id: s.id, category: s.category, status: statusOf(s, spec), summary,
      summarySource: s.summary ? 'sidecar' : spec?.summary ? spec.summarySource : g?.notes ? 'guide notes' : 'none',
      realms,
      ...(arsenalId ? {arsenalId} : {}),
      tags: [...new Set([...s.tags, ...spec?.tags ?? [], ...g ? [g.group, g.role] : [], ...nameTags(s.id)].filter(Boolean).map(canonicalTag)), ...inOrcKit(s, spec) ? [ORC_KIT_TAG] : []].sort(),
      spec: spec?.spec ?? null,
      size: spec?.size ?? unknownSize(),
      ...(spec?.lengthStuds ? {lengthStuds: spec.lengthStuds} : {}),
      front: spec?.front ?? 'unknown', pivot: spec?.pivot ?? 'unknown', collision: spec?.collision ?? 'unknown', modules: spec?.modules ?? 'unknown',
      ...(spec?.pieces ? {pieces: spec.pieces} : {}),
      ids: s.ids,
      placement: s.placement || guidePlacement ? {...guidePlacement, ...s.placement} : null,
      usage: s.usage ?? null,
      importCorrection: s.importCorrection ?? null,
      ...(spec?.importNote ? {importNote: spec.importNote} : {}),
      ...Object.fromEntries(['supersededBy', 'planned', 'specMissing', 'unmergedBranch', 'placed', 'notes', 'parts'].filter(k => s[k] !== undefined && !stale.includes(k)).map(k => [k, s[k]])),
    };
  }).sort((a, b) => a.id < b.id ? -1 : 1);
}

const hasCurrentId = r => r.ids.some(i => i.state === 'current' && i.type !== 'Image');
export function gaps(catalog) {
  return {
    'missing summary': catalog.filter(r => !r.summary).map(r => r.id),
    'missing placement or usage': catalog.filter(r => !r.placement && !r.usage).map(r => r.id),
    'missing Model/Mesh id (planned included)': catalog.filter(r => !hasCurrentId(r)).map(r => r.id),
    'categories without a planned list': CATEGORIES.filter(c => !catalog.some(r => r.category === c && r.planned)),
  };
}

const short = (text, n = 80) => {
  const t = text.replace(/\s+/g, ' ').replace(/\|/g, '/').trim();
  return t.length <= n ? t : `${t.slice(0, n - 3).trimEnd()}...`;
};
const dim = v => v === null ? '?' : String(Math.round(v * 10) / 10);

export function renderMarkdown(catalog) {
  const out = [`# Model catalogue

Generated on main after each merge (.github/workflows/model-catalog.yml). Do not edit it or commit it in a pull request.

How to use it:
- Query full records (JSON): \`node tools/model-catalog.mjs find --category weapon --realm human --status uploaded\`
  (also \`--tag oak\`, \`--id env-veg-oak-a\`; filters combine).
- Add a model: add its spec, then \`node tools/model-catalog.mjs seed\` (or write \`assets/catalog/models/<id>.json\`), record Roblox ids
  in an \`assets/catalog/*.md\` table and the sidecar, then \`node --test tests/*.test.mjs\`.
- Preview it locally with \`node tools/model-catalog.mjs generate\`, then drop the change: \`git checkout -- docs/MODEL-CATALOG.md docs/ORC-KIT.md\` (generate also writes the orc kit overview).
- Merge conflict in this file: take the version from main.
- [MODEL-INVENTORY.md](MODEL-INVENTORY.md) is a dated audit of game definitions and templates (races, creatures, items in code);
  this file lists 3D models (specs, uploaded ids, planned ones).

Line format: \`id\` | size W x D x H in studs | status | realms | tags | summary. Sizes use the source frame named in \`find\` output;
\`?\` is unknown. Status is derived: planned, built (spec exists, or, while there is none, built on an unmerged branch, marked "unmerged"), uploaded
(current Model or Mesh id), placed (sidecar evidence). "placed" rests on catalogue text, not on a Studio check.
`];
  out.push('## Counts by status\n', '| Category | ' + STATUSES.join(' | ') + ' | total |', '|---|' + '---:|'.repeat(STATUSES.length + 1));
  const count = (rows, s) => rows.filter(r => r.status === s).length;
  for (const c of CATEGORIES) {
    const rows = catalog.filter(r => r.category === c);
    out.push(`| ${c} | ${STATUSES.map(s => count(rows, s)).join(' | ')} | ${rows.length} |`);
  }
  out.push(`| **all** | ${STATUSES.map(s => count(catalog, s)).join(' | ')} | ${catalog.length} |`, '', '## Gaps', '');
  for (const [name, list] of Object.entries(gaps(catalog))) {
    out.push(`- **${name}** (${list.length}): ${list.length > 12 ? `${list.slice(0, 12).join(', ')}, ...` : list.join(', ') || 'none'}`);
  }
  const kits = catalog.filter(r => r.parts);
  if (kits.length) out.push('', '## Part kits', '', ...kits.map(r => `- \`${r.id}\`: parts in \`${r.parts}\``));
  for (const c of CATEGORIES) {
    const rows = catalog.filter(r => r.category === c);
    if (!rows.length) continue;
    out.push('', `## ${c}`, '');
    for (const r of rows) {
      const s = r.size;
      out.push(`- \`${r.id}\` | ${dim(s.widthStuds)}x${dim(s.depthStuds)}x${dim(s.heightStuds)} | ${r.status}${r.unmergedBranch ? ` (built on branch ${r.unmergedBranch}, unmerged)` : r.specMissing ? ' (no spec)' : ''} | ${r.realms.join(',') || '-'} | ${r.tags.slice(0, 4).join(',') || '-'} | ${r.summary ? short(r.summary) : '(no summary)'}`);
    }
  }
  return out.join('\n') + '\n';
}

const ORC_KIT_PICTURES = 'images/orc-kit';
const modelId = r => r.ids.find(i => i.state === 'current' && i.type === 'Model')?.id ?? null;
const picture = (r, has) => has(r.id) ? `![${r.id}](${ORC_KIT_PICTURES}/${r.id}.jpg)` : 'no picture';
export const orcKit = catalog => catalog.filter(r => r.tags.includes(ORC_KIT_TAG));
export const hasOrcKitPicture = (root, id) => fs.existsSync(path.join(root, 'docs', ORC_KIT_PICTURES, `${id}.jpg`));

// hasPicture(id) says whether docs/images/orc-kit/<id>.jpg exists; a missing picture is shown as text, never an error.
export function renderOrcKit(catalog, hasPicture = () => false) {
  const kit = orcKit(catalog), up = kit.filter(r => modelId(r)), rest = kit.filter(r => !modelId(r));
  const out = [`# Orc kit

Generated on main after each merge (.github/workflows/model-catalog.yml), together with [MODEL-CATALOG.md](MODEL-CATALOG.md). Do not edit it or commit it in a pull request.

The orc kit is every model whose id starts with \`env-\`, whose realms include \`orc\` and whose tags include \`toy\` (the tag \`orc-kit\` is derived by tools/model-catalog.mjs, not written into the sidecars).
${kit.length} pieces: ${up.length} uploaded, ${rest.length} not uploaded yet. The older orc families (\`env-ashlands-*\`, \`env-surprise-orc-*\`, \`env-orchouse-*\`, \`env-furniture-orc-*\`) are not part of it.

How to reuse it:
- Load a piece by its asset id (a Model, for example with InsertService:LoadAsset); the asset id column below is the current one. After loading, set MeshPart.Color to white, Anchored and CanCollide as the records in assets/catalog/roblox-model-ids-toyorc.md describe.
- Pieces sit on a 16 stud grid; the pivot, front and sockets of one piece are in assets/specs/<id>.json.
- Collision and placement come from the layout data files tools/studio/toy_orc_*_data.luau (generated by tools/gen/toy_orc_*_layout.py): the visual meshes never collide, the data lists the collision boxes.
- Query one piece or the whole kit: \`node tools/model-catalog.mjs find --tag orc-kit\` (add \`--category\`, \`--status\`).
- Old against new: the tables in [TOY-ORC-LANDSCAPE.md](TOY-ORC-LANDSCAPE.md) and [TOY-ORC-BUILDINGS.md](TOY-ORC-BUILDINGS.md) show which older model each toy piece replaces.

Status is the catalogue status (uploaded means a current Model id exists; it says nothing about a walk test). Pictures are our own Blender renders (three-quarter view); "no picture" means none was made yet.
`];
  const table = rows => {
    for (const c of CATEGORIES) {
      const list = rows.filter(r => r.category === c);
      if (!list.length) continue;
      out.push('', `### ${c} (${list.length})`, '', '| Picture | Piece | Summary | Asset id | Size (studs) | Status |', '|---|---|---|---|---|---|');
      for (const r of list) {
        const z = r.size;
        out.push(`| ${picture(r, hasPicture)} | \`${r.id}\` | ${r.summary ? short(r.summary, 160) : '(no summary)'} | ${modelId(r) ?? '-'} | ${dim(z.widthStuds)}x${dim(z.depthStuds)}x${dim(z.heightStuds)} | ${r.status} |`);
      }
    }
  };
  out.push('## Uploaded pieces', '');
  table(up);
  out.push('', '## Not uploaded yet', '');
  if (rest.length) table(rest); else out.push('None.');
  return out.join('\n') + '\n';
}

export function find(catalog, filters) {
  const match = {realm: (r, v) => r.realms.includes(v), category: (r, v) => r.category === v, tag: (r, v) => r.tags.includes(v), status: (r, v) => r.status === v, id: (r, v) => r.id === v};
  const valid = {realm: REALMS, category: CATEGORIES, status: STATUSES, tag: [...new Set(catalog.flatMap(r => r.tags))].sort(), id: catalog.map(r => r.id)};
  const entries = Object.entries(filters).map(([k, v]) => [k, k === 'tag' ? canonicalTag(v) : v]);
  for (const [k, v] of entries) {
    if (!Object.hasOwn(match, k)) throw new Error(`unknown filter --${k}; valid filters: ${Object.keys(match).map(f => `--${f}`).join(', ')}`);
    if (valid[k].includes(v)) continue;
    const hint = k === 'realm' && valid.tag.includes(canonicalTag(v)) ? ` (${v} is not a realm, use --tag ${v})` : '';
    throw new Error(`unknown ${k} ${v}${hint}; valid values: ${valid[k].join(', ')}`);
  }
  return catalog.filter(r => entries.every(([k, v]) => match[k](r, v)));
}

const lf = s => s.replace(/\r\n/g, '\n');
const renderKit = (catalog, root) => renderOrcKit(catalog, id => hasOrcKitPicture(root, id));
export const isCurrent = (root = ROOT) => {
  const file = path.join(root, 'docs', 'MODEL-CATALOG.md'), kitFile = path.join(root, 'docs', 'ORC-KIT.md');
  if (!fs.existsSync(file) || !fs.existsSync(kitFile)) return false;
  const catalog = buildCatalog(root);
  return lf(fs.readFileSync(file, 'utf8')) === renderMarkdown(catalog) && lf(fs.readFileSync(kitFile, 'utf8')) === renderKit(catalog, root);
};

function main([command, ...args]) {
  const target = path.join(ROOT, 'docs', 'MODEL-CATALOG.md');
  if (command === 'generate' && args[0] === '--check') {
    if (isCurrent()) return console.log('docs/MODEL-CATALOG.md and docs/ORC-KIT.md are current');
    console.error('docs/MODEL-CATALOG.md or docs/ORC-KIT.md is stale: run node tools/model-catalog.mjs generate');
    process.exitCode = 1;
  } else if (command === 'generate' && !args.length) {
    const catalog = buildCatalog();
    fs.writeFileSync(target, renderMarkdown(catalog));
    fs.writeFileSync(path.join(ROOT, 'docs', 'ORC-KIT.md'), renderKit(catalog, ROOT));
    console.log(`wrote docs/MODEL-CATALOG.md (${catalog.length} models) and docs/ORC-KIT.md (${orcKit(catalog).length} pieces)`);
  } else if (command === 'find') {
    const filters = {};
    for (let i = 0; i < args.length; i += 2) {
      if (!args[i].startsWith('--') || args[i + 1] === undefined) throw new Error('find takes --filter value pairs');
      filters[args[i].slice(2)] = args[i + 1];
    }
    console.log(JSON.stringify(find(buildCatalog(ROOT, {lenient: true}), filters), null, 2));
  } else if (command === 'seed' && !args.length) {
    const {created, unmatched} = seed(ROOT, loadSpecs(ROOT));
    console.log(`created ${created.length} sidecars`);
    console.log(`unmatched names (${unmatched.length}):${unmatched.map(u => `\n  ${u}`).join('')}`);
  } else {
    console.error('usage: model-catalog.mjs generate [--check] | find [--realm|--category|--tag|--status|--id value] | seed');
    process.exitCode = 2;
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) {
  try {
    main(process.argv.slice(2));
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
