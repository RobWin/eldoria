#!/usr/bin/env node
// Asset overview for the game owner (German UI): what exists in Blender, what is uploaded to Roblox, what is really placed
// in the live draft place (from a Studio snapshot). Read-only: it reads the model catalogue (tools/model-catalog.mjs), sibling
// worktrees, id lists (assets/catalog/*ids*.md) and the snapshot files, and writes katalog.json + katalog.html.
//
//   node tools/asset-overview.mjs [--out DIR] [--snapshot FILE] [--models FILE] [--projects DIR] [--claude-worktrees DIR]
//   node tools/asset-overview.mjs --from katalog.json [--out DIR] [--pict-projects DIR] [--no-network]
//
// --from skips all collection and renders the page from an existing katalog.json (same entries as seen before). --out must then
// differ from the folder of that file. Both modes add pictures per entry: a Blender render (assets/previews of all eldoria*
// folders and worktrees, exact name match only) and Roblox's public thumbnail of the uploaded Model (tools/asset-pictures.mjs).
//
// The three columns are independent: Blender = a .blend file really exists on disk; Roblox = a Model/Mesh/other asset id is
// recorded; Karte = found in the snapshot only. The catalogue "status" text is never used. No dependencies; the only network use is
// the public Roblox thumbnail API (asset ids only) for the pictures.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
import {buildCatalog, ROOT} from './model-catalog.mjs';
import {buildPictures, INGAME_SOURCES} from './asset-pictures.mjs';

const arg = (n, d) => { const i = process.argv.indexOf(n); return i > 0 && process.argv[i + 1] ? process.argv[i + 1] : d; };
const FROM = arg('--from', null);
const NO_NETWORK = process.argv.includes('--no-network');
const OUT = path.resolve(arg('--out', path.join(os.homedir(), 'Documents', 'EldoriaBackup', FROM ? 'katalog-bilder' : 'katalog')));
if (FROM && OUT === path.dirname(path.resolve(FROM))) { console.error('--out darf nicht der Ordner der --from-Datei sein'); process.exit(1); }
const PICT_PROJECTS = arg('--pict-projects', path.join(os.homedir(), 'projects'));
const SNAP = arg('--snapshot', path.join(OUT, 'snapshot-v75.txt'));
const MODELS = arg('--models', path.join(OUT, 'snapshot-v75-modelle.json'));
const PROJECTS = arg('--projects', path.dirname(ROOT));
// Agent worktrees of the main checkout (.claude/worktrees/*): scanned for .blend files only (assets/source).
const CLAUDE_WT = arg('--claude-worktrees', path.join(PROJECTS, 'eldoria', '.claude', 'worktrees'));

const readJson = f => JSON.parse(fs.readFileSync(f, 'utf8'));
const exists = f => { try { return fs.existsSync(f); } catch { return false; } };
const ls = d => { try { return fs.readdirSync(d); } catch { return []; } };
const slug = s => String(s).toLowerCase().replace(/\([^)]*(\)|$)/g, ' ').replace(/[^a-z0-9]+/g, '-').replace(/^-+|-+$/g, '');

export const CATS = ['Vegetation', 'Gebäude', 'Figuren', 'Waffen', 'Berge/Fels', 'Ruinen', 'Requisiten', 'Effekte/Texturen'];
const RUIN = /(ruin|burnt|burned|broken|wreck|rubble|collapsed|charred|toppled|abandoned|war-damage|destroyed|scorched)/;
const STRUCT = /(house|cottage|tower|wall|gate|hall|bridge|keep|inn|hut|tent|kit|castle|palisade|fort|chapel|temple|barn|mill|well|shrine|stair|roof|door|window|pillar|portal|abbey|crypt|forge|smithy|fence|dock|pier|stall)/;
const VEG = /(veg|tree|bush|fern|grass|flower|moss|shrub|root|stump|reed|mushroom|vine|leaf|petal|bramble|thorn|heather|lichen|clover|sapling|bark|oak|birch|willow|pine|spruce)/;
const ROCK = /(rock|boulder|cliff|stone|peak|mountain|basalt|talus|crystal|scree|outcrop|ridge)/;
const FIG = /(orc-body|body|goblin|wolf|troll|ogre|character|creature|dwarf-v|elf-v|human-v|bandit-)/;

// Weapons without a catalogue sidecar, named explicitly (a broad name pattern would also catch env-markkit-warden-shield-*).
export const WEAPON_IDS = new Set(['bowOrcHorn', 'crossbowDwarfHeavy'].map(x => x.toLowerCase()));
/** Directories holding .blend sources of the agent worktrees below base (assets/source only). */
export function claudeBlendDirs(base) {
  return ls(base).sort().map(n => ({wt: `eldoria/.claude/worktrees/${n}`, dir: path.join(base, n, 'assets', 'source')}));
}

// Hand-written. Every pair was checked against the description and the .blend name; the preview render was also opened for all
// of them except u08 (boneclub), which has no render at all and is matched by name and description only. Planned weapon entry -> .blend base
// names (without .blend) that really are that weapon. Anything not listed stays unmatched and appears in "Nicht zugeordnet".
export const BLEND_ALIASES = {
  'planned-weapon-o14': ['eldoria-weapon-bow-orc-hornbow-v1'],
  'planned-weapon-d14': ['eldoria-weapon-crossbow-dwarf-heavy-v1'],
  'planned-weapon-d12': ['eldoria-weapon-hammer-dwarf-forgehammer-v1'],
  'planned-weapon-e12': ['eldoria-weapon-hammer-elf-briarclub-v1'],
  'planned-weapon-g08': ['eldoria-weapon-hammer-goblin-nailclub-v1'],
  'planned-weapon-o11': ['eldoria-weapon-hammer-orc-spikedclub-v1'],
  'planned-weapon-u08': ['eldoria-weapon-hammer-undead-boneclub-v1'],
  'planned-weapon-h04': ['eldoria-weapon-rapier-v3'],
  'planned-weapon-t05': ['eldoria-weapon-spear-ogre-v1'],
  'planned-weapon-l04': ['eldoria-weapon-spear-stormcaller-v1'],
  'planned-weapon-o15': ['eldoria-weapon-staff-orc-druid-v1'],
};
// Id-list names that are the same weapon as a catalogue entry (BowOrcHorn = o14 horn bow, CrossbowDwarfHeavy = d14 heavy crossbow).
export const MERGE_ENTRIES = {BowOrcHorn: 'planned-weapon-o14', CrossbowDwarfHeavy: 'planned-weapon-d14'};
// Model ids that one worktree's id list records under the name "-" (assets/catalog/roblox-landscape-asset-ids.md lines 243-244 of
// the eldoria-four copy; the same rows name them BowOrcHorn / CrossbowDwarfHeavy, spec eldoria-weapon-*-hornbow / -heavy-v1).
export const MERGE_IDS = {'131663803093201': 'planned-weapon-o14', '124062969224953': 'planned-weapon-d14'};

/** Built weapon .blend files (eldoria-weapon-*) that no catalogue entry claims: one card each, id = file name. */
export function extraWeaponEntries(blends, used) {
  return [...blends.entries()].filter(([k, v]) => /^eldoria-weapon-/.test(k) && !used.has(k) && v.some(x => x.bytes > 0)).map(([k]) => k).sort();
}

/** Every 9-16 digit number in the code files below dir (asset ids). Returns Map(id -> [relative files, max 3]). */
export function scanCodeIds(dir, exts = /\.(luau|lua|json)$/i) {
  const found = new Map();
  const walk = d => {
    for (const e of (() => { try { return fs.readdirSync(d, {withFileTypes: true}); } catch { return []; } })()) {
      const p = path.join(d, e.name);
      if (e.isDirectory()) { walk(p); continue; }
      if (!exts.test(e.name)) continue;
      let t; try { t = fs.readFileSync(p, 'utf8'); } catch { continue; }
      for (const m of t.matchAll(/(?<![0-9])(\d{9,16})(?![0-9])/g)) {
        const l = found.get(m[1]) ?? []; const rel = path.relative(dir, p).replaceAll('\\', '/');
        if (!l.includes(rel) && l.length < 3) l.push(rel);
        found.set(m[1], l);
      }
    }
  };
  walk(dir);
  return found;
}

export function categoryOf(entry) {
  const id = entry.id.toLowerCase();
  if (entry.nonModel) return 'Effekte/Texturen';
  const c = entry.catalogCategory;
  if (WEAPON_IDS.has(id)) return 'Waffen';
  if (c === 'weapon' || c === 'ammunition') return 'Waffen';
  if (c === 'accessory' && /quiver/.test(id)) return 'Waffen';
  if (c === 'vegetation') return 'Vegetation';
  if (c === 'character-kit' || c === 'character-body' || c === 'creature') return 'Figuren';
  if (c === 'rock' || c === 'terrain') return RUIN.test(id) ? 'Ruinen' : 'Berge/Fels';
  if (c === 'structure') return RUIN.test(id) ? 'Ruinen' : 'Gebäude';
  if (c === 'prop') return RUIN.test(id) ? 'Ruinen' : 'Requisiten';
  if (c === 'accessory') return 'Requisiten';
  // not in a catalogue sidecar: guess from the name only
  if (RUIN.test(id)) return 'Ruinen';
  if (/(^|-)veg(-|$)/.test(id) || VEG.test(id) && !STRUCT.test(id)) return 'Vegetation';
  if (STRUCT.test(id)) return 'Gebäude';
  if (FIG.test(id)) return 'Figuren';
  if (ROCK.test(id)) return 'Berge/Fels';
  return 'Requisiten';
}

function collect() {
// ---------------------------------------------------------------- worktrees
const worktrees = ls(PROJECTS).filter(n => /^eldoria/.test(n) && !/backup|node_modules/i.test(n) && exists(path.join(PROJECTS, n, '.git'))).sort();
const MAIN = path.basename(ROOT);
const wtDir = n => path.join(PROJECTS, n);

// ---------------------------------------------------------------- catalogue (single source: buildCatalog)
const catalog = buildCatalog();
const entries = new Map();
for (const c of catalog) {
  entries.set(c.id, {
    id: c.id, key: c.id, catalogCategory: c.category, inCatalog: true, summary: c.summary ?? null, realms: c.realms ?? [], spec: c.spec ?? null,
    ids: c.ids.map(i => ({type: i.type, id: String(i.id), state: i.state, name: i.name ?? null, source: 'Katalog-Sidecar'})),
    supersededBy: c.supersededBy ?? null, branches: [], planned: !!c.planned,
  });
}
// sidecars of the other worktrees: ids / entries that only exist on a branch
for (const w of worktrees) {
  if (w === MAIN) continue;
  const dir = path.join(wtDir(w), 'assets', 'catalog', 'models');
  for (const f of ls(dir).filter(x => x.endsWith('.json'))) {
    let j; try { j = readJson(path.join(dir, f)); } catch { continue; }
    if (!j.id) continue;
    let e = entries.get(j.id);
    if (!e) {
      e = {id: j.id, key: j.id, catalogCategory: j.category ?? null, inCatalog: false, summary: j.summary ?? null, realms: j.realms ?? [], spec: null, ids: [], supersededBy: j.supersededBy ?? null, branches: []};
      entries.set(j.id, e);
    }
    if (!e.branches.includes(w)) e.branches.push(w);
    for (const i of j.ids ?? []) {
      if (!e.ids.some(x => x.id === String(i.id))) e.ids.push({type: i.type, id: String(i.id), state: i.state, name: i.name ?? null, source: `Sidecar im Ordner ${w}`});
    }
  }
}

// ---------------------------------------------------------------- blender files
const blends = new Map(); // basename -> [{wt, file, bytes}]
for (const w of worktrees) {
  const dirs = [path.join(wtDir(w), 'assets', 'source'), path.join(wtDir(w), 'assets', 'ui', 'nav-icons')];
  for (const d of dirs) for (const f of ls(d).filter(x => x.endsWith('.blend'))) {
    const p = path.join(d, f); let bytes = 0; try { bytes = fs.statSync(p).size; } catch { /* ignore */ }
    const k = f.slice(0, -6);
    if (!blends.has(k)) blends.set(k, []);
    blends.get(k).push({wt: w, file: path.relative(PROJECTS, p).replaceAll('\\', '/'), bytes});
  }
}
for (const {wt, dir} of claudeBlendDirs(CLAUDE_WT)) for (const f of ls(dir).filter(x => x.endsWith('.blend'))) {
  const p = path.join(dir, f); let bytes = 0; try { bytes = fs.statSync(p).size; } catch { /* ignore */ }
  const k = f.slice(0, -6);
  if (!blends.has(k)) blends.set(k, []);
  blends.get(k).push({wt, file: path.relative(PROJECTS, p).replaceAll('\\', '/'), bytes});
}
const blendFor = (e) => {
  const specName = e.spec ? path.basename(e.spec, '.json') : null;
  const own = [...(blends.get(e.id) ?? []), ...(blends.get(`eldoria-${e.id}`) ?? []), ...(BLEND_ALIASES[e.id] ?? []).flatMap(a => blends.get(a) ?? [])];
  const kit = specName && specName !== e.id ? [...(blends.get(`eldoria-${specName}`) ?? []), ...(blends.get(specName) ?? [])] : [];
  const pick = list => ({here: list.filter(x => x.wt === MAIN && x.bytes > 0), other: list.filter(x => x.wt !== MAIN && x.bytes > 0)});
  const o = pick(own), k = pick(kit);
  if (o.here.length) return {state: 'ja', files: o.here.map(x => x.file)};
  if (k.here.length) return {state: 'kit', files: k.here.map(x => x.file), note: 'Stück liegt in der Kit-Datei; ob es darin enthalten ist, wurde nicht einzeln geprüft'};
  if (o.other.length) return {state: 'nur-anderer-ordner', files: o.other.map(x => x.file)};
  if (k.other.length) return {state: 'kit-anderer-ordner', files: k.other.map(x => x.file), note: 'nur Kit-Datei in anderem Ordner'};
  return {state: 'nein', files: []};
};

// ---------------------------------------------------------------- id lists (markdown tables)
const MD_GLOBS = f => /ids.*\.md$|registry.*\.md$|UPLOAD.*\.md$/.test(f);
const NONMODEL_HEADING = /texture|trim sheet|trim-sheet|icons|skies|bark|store fire|fx kit|third-party test packs|rotating/i;
const rows = [];
function parseMd(file, wt, base) {
  const lines = fs.readFileSync(file, 'utf8').split(/\r?\n/);
  let heading = ''; let header = null;
  const isAudio = /audio/i.test(base);
  for (let n = 0; n < lines.length; n++) {
    const l = lines[n];
    if (/^#{1,4} /.test(l)) { heading = l.replace(/^#+\s*/, ''); header = null; continue; }
    if (!l.startsWith('|')) { header = null; continue; }
    const cells = l.split('|').slice(1, -1).map(s => s.trim());
    if (cells.every(c => /^:?-+:?$/.test(c))) continue;
    if (!header) { header = cells.map(c => c.toLowerCase()); continue; }
    const out = [];
    cells.forEach((c, i) => {
      const h = header[i] ?? '';
      if (/operation|creator|uploader|source|note|use|status|revision|moderation|date|set|sets|version|places|state|change/.test(h) && !/first upload/.test(h) && h !== 'model asset id') return;
      if (!/(\bid\b|meshid|mesh id|assetid|albedo|normal|roughness|first upload|faces|^asset$|^map$)/.test(h) && !/^\d{9,}$/.test(c.replace(/[`\s]|rbxassetid:\/\//g, ''))) return;
      for (const m of c.matchAll(/\b(\d{9,16})\b/g)) out.push({id: m[1], col: h});
    });
    if (!out.length) continue;
    const name = (cells[0] ?? '').replace(/[`*]/g, '').trim();
    const typeCol = header.indexOf('type'); const typeCell = typeCol >= 0 ? cells[typeCol] : '';
    const licCol = header.findIndex(h => /licen[cs]e/.test(h));
    const rowText = cells.join(' ');
    for (const o of out) {
      let type = 'Model', nonModel = false;
      if (isAudio) { type = 'Audio'; nonModel = true; }
      else if (/image/i.test(typeCell) || /albedo|normal|roughness|faces/.test(o.col) || NONMODEL_HEADING.test(heading) && !/mesh/.test(o.col)) { type = 'Image'; nonModel = true; }
      else if (/mesh/.test(o.col) || /first upload/.test(o.col)) type = 'Mesh';
      if (/first upload/.test(o.col)) { /* unused first upload */ }
      const superseded = /first upload/.test(o.col) || /\bsuperseded\b/i.test(rowText);
      rows.push({name, id: o.id, type, nonModel, state: superseded ? 'superseded' : 'current', heading, col: o.col, file: `${wt}/${base}`, wt, licence: licCol >= 0 ? cells[licCol] : null, title: isAudio ? cells[2] ?? null : null, cue: isAudio ? name : null});
    }
  }
}
for (const w of worktrees) {
  const targets = [];
  for (const sub of ['assets/catalog', 'docs']) for (const f of ls(path.join(wtDir(w), sub))) if (f.endsWith('.md') && MD_GLOBS(f) && (sub !== 'docs' || /UPLOAD/.test(f))) targets.push([path.join(wtDir(w), sub, f), f]);
  for (const [p, f] of targets) { try { parseMd(p, w, f); } catch (err) { console.error('md', p, err.message); } }
}
// FX / icon ids named in code (Luau), current worktree only
function parseLuauIds(rel, group) {
  const p = path.join(ROOT, rel); if (!exists(p)) return;
  for (const l of fs.readFileSync(p, 'utf8').split(/\r?\n/)) {
    const m = /^\s*([A-Za-z_][\w]*)\s*=\s*"rbxassetid:\/\/(\d{6,16})"/.exec(l);
    if (m) rows.push({name: `${group}: ${m[1]}`, id: m[2], type: 'Image', nonModel: true, state: 'current', heading: group, col: 'code', file: `${MAIN}/${rel}`, wt: MAIN, licence: null});
  }
}
parseLuauIds('src/shared/Eldoria/FxDefs.luau', 'FX');
parseLuauIds('src/shared/Eldoria/NavigationIcons.luau', 'Symbol');
const codeIds = scanCodeIds(path.join(ROOT, 'src'));
const licenceExceptions = (() => { try { return readJson(path.join(ROOT, 'assets', 'catalog', 'license-exceptions.json')).assets ?? {}; } catch { return {}; } })();

// attach md rows to catalogue entries
const byIdIndex = new Map(); // roblox id -> entry id
for (const e of entries.values()) for (const i of e.ids) byIdIndex.set(i.id, e.id);
const nameIndex = new Map();
for (const e of entries.values()) nameIndex.set(slug(e.id), e.key);
// Names used in the snapshot / id lists that differ from the catalogue id (display name vs. catalogue slug). Only applied
// when the target entry exists; resolved BEFORE an orphan entry would be created.
const ALIASES = {
  'ember-crust-patch': 'env-veg-ember-crust', 'charred-root-patch': 'env-veg-charred-roots', 'buttercup-patch': 'env-veg-buttercup',
  'bone-thorn-spikes': 'env-veg-bone-thorns', 'gentian-patch': 'env-veg-gentian', 'moonbell-patch': 'env-veg-moonbell', 'oak-sapling': 'env-veg-sapling-oak',
};
const aliasOf = (k) => {
  const t = ALIASES[k] ?? k.replace(/^broadleaf-oak-([a-z])$/, 'env-veg-oak-$1');
  return t !== k && entries.has(t) ? t : null;
};
const orphans = new Map(); // roblox id -> aggregated row
for (const r of rows) {
  if (byIdIndex.has(r.id)) { const e = entries.get(byIdIndex.get(r.id)); const i = e.ids.find(x => x.id === r.id); i.listed = [...new Set([...(i.listed ?? []), r.file])]; continue; }
  const rk = slug(r.name.replace(/\s+(albedo|normal|roughness)$/i, ''));
  const target = !r.nonModel ? nameIndex.get(rk) ?? aliasOf(rk) : null;
  if (target) {
    const e = entries.get(target);
    e.ids.push({type: r.type, id: r.id, state: r.state, name: null, source: `Id-Liste ${r.file}`, nameMatch: true, listed: [r.file]});
    byIdIndex.set(r.id, target);
    continue;
  }
  const o = orphans.get(r.id);
  if (!o) orphans.set(r.id, {...r, files: [r.file]}); else if (!o.files.includes(r.file)) o.files.push(r.file);
}
// non-matching rows become own entries, one per (name, kind)
for (const o of orphans.values()) {
  const key = o.nonModel ? `${o.heading}: ${o.name}` : o.name;
  const idKey = o.nonModel ? `nm:${slug(key)}` : slug(o.name) || `id-${o.id}`;
  let e = entries.get(idKey);
  if (!e) {
    e = {id: o.nonModel ? key : o.name, key: idKey, catalogCategory: null, inCatalog: false, summary: o.title ? `${o.cue}: ${o.title}` : o.heading, realms: [], spec: null, ids: [], supersededBy: null, branches: [], nonModel: o.nonModel, licenceText: o.licence, group: o.nonModel ? o.heading : undefined};
    entries.set(idKey, e);
  }
  e.ids.push({type: o.type, id: o.id, state: o.state, name: null, source: `Id-Liste ${o.files.join(', ')}`, listed: o.files});
  byIdIndex.set(o.id, idKey);
}
for (const e of entries.values()) if (!e.nonModel) nameIndex.set(slug(e.id), e.key);
// same weapon under two names: fold the id-list entry into the catalogue entry
for (const [from, to] of Object.entries(MERGE_ENTRIES)) {
  const f = [...entries.values()].find(x => x.id === from), t = entries.get(to);
  if (!f || !t) continue;
  for (const i of f.ids) if (!t.ids.some(x => x.id === i.id)) t.ids.push(i);
  for (const i of t.ids) byIdIndex.set(i.id, t.key);
  (t.altNames ??= []).push(from);
  entries.delete(f.key); nameIndex.set(slug(from), t.key);
}
for (const [rid, to] of Object.entries(MERGE_IDS)) {
  const t = entries.get(to);
  if (!t) continue;
  for (const f of [...entries.values()].filter(x => x !== t && x.ids.some(i => i.id === rid))) {
    for (const i of f.ids) if (!t.ids.some(x => x.id === i.id)) t.ids.push(i);
    entries.delete(f.key);
  }
  for (const i of t.ids) byIdIndex.set(i.id, t.key);
}
const entryBySlug = k => nameIndex.get(k) ?? nameIndex.get(k.replace(/-v\d+$/, '')) ?? aliasOf(k);

// ---------------------------------------------------------------- licence
const specLicence = e => {
  const cands = [e.spec ? path.join(ROOT, e.spec) : null, path.join(ROOT, 'assets', 'specs', `${e.id}.json`)].filter(Boolean);
  for (const p of cands) if (exists(p)) { try { const j = readJson(p); const l = j.license ?? j.licence; if (typeof l === 'string' && l.trim()) return l.trim(); } catch { /* ignore */ } }
  return null;
};
for (const e of entries.values()) {
  const ex = e.ids.map(i => licenceExceptions[i.id]).find(Boolean);
  e.licence = ex ? `Ausnahme (Herkunft ungeprüft): ${ex.rationale ?? ex.use ?? ''}` : e.licenceText ?? specLicence(e) ?? 'unbekannt';
}

// ---------------------------------------------------------------- snapshot
const snap = {version: null, date: null, place: null, scopes: []};
if (exists(SNAP)) {
  let cur = null;
  for (const l of fs.readFileSync(SNAP, 'utf8').split(/\r?\n/)) {
    const h = /^ASSETSNAPSHOT place=(\d+) version=(\d+) date=(\S+)/.exec(l);
    if (h) { snap.place = h[1]; snap.version = Number(h[2]); snap.date = h[3]; continue; }
    const s = /^SCOPE (\S+) (\d+)/.exec(l);
    if (s) { cur = {scope: s[1], declared: Number(s[2]), items: []}; snap.scopes.push(cur); continue; }
    if (cur && l.trim()) for (const part of l.split(';')) {
      const a = part.indexOf(':'), b = part.indexOf(':', a + 1);
      if (a > 0 && b > a) cur.items.push({id: part.slice(0, a), count: Number(part.slice(a + 1, b)), name: part.slice(b + 1)});
    }
  }
}
const modelSnap = exists(MODELS) ? readJson(MODELS) : {models: {}, meshes: {}};
const scopeKind = s => s === 'workspace' ? 'welt' : s.startsWith('template:') ? 'vorlage' : s.startsWith('runtime:') ? 'laufzeit' : 'welt';

// name keys for catalogue entries (unique only)
const keyMap = new Map();
const addKey = (k, id, tier) => { if (!k) return; const cur = keyMap.get(k); if (!cur) keyMap.set(k, {ids: new Set([id]), tier}); else if (cur.tier === tier) cur.ids.add(id); else if (tier < cur.tier) keyMap.set(k, {ids: new Set([id]), tier}); };
for (const e of entries.values()) {
  if (e.nonModel) continue;
  const s = slug(e.id);
  addKey(s, e.key, 1); addKey(s.replace(/^env-/, ''), e.key, 1);
  addKey(s.replace(/^env-veg-/, ''), e.key, 2);
  addKey(s.replace(/^env-[a-z]+-/, ''), e.key, 3);
}
const entryByName = (name) => {
  const base = name.includes('__') ? name.split('__')[0] : name;
  const k = slug(base);
  const hit = keyMap.get(k) ?? keyMap.get(k.replace(/-v\d+$/, ''));
  if (hit && hit.ids.size === 1) return {id: [...hit.ids][0], tier: hit.tier, base};
  if (hit) return null; // ambiguous
  const al = aliasOf(k.replace(/-v\d+$/, ''));
  if (al) return {id: al, tier: 2, base};
  // snapshot mesh names are cut at exactly 28 characters: prefix match, unique entry only
  if (name.length === 28 && k.length >= 12) {
    const ids = new Set();
    for (const [key, v] of keyMap) if (key.startsWith(k)) for (const i of v.ids) ids.add(i);
    if (ids.size === 1) return {id: [...ids][0], tier: 2, base};
  }
  return null;
};

const world = new Map(); // entry id -> {scopes:{welt,vorlage,laufzeit}:{count,names}, match:set}
const touch = (id) => { if (!world.has(id)) world.set(id, {welt: 0, vorlage: 0, laufzeit: 0, templates: {}, matches: new Set(), quelle: new Set(), modellname: 0}); return world.get(id); };
const snapUnmatched = [];
for (const sc of snap.scopes) {
  const kind = scopeKind(sc.scope);
  const perEntry = new Map(); // max over parts of one entry (parts of one model share the count)
  for (const it of sc.items) {
    if (/^COL /.test(it.name)) continue;
    let id = byIdIndex.get(it.id); let how = 'Id';
    if (!id) { const h = entryByName(it.name); if (h) { id = h.id; how = h.tier === 1 ? 'Namens-Treffer' : 'Namens-Treffer (gekürzter Name)'; } }
    if (!id) { snapUnmatched.push({scope: sc.scope, meshId: it.id, count: it.count, name: it.name}); continue; }
    const p = perEntry.get(id) ?? {count: 0, how};
    p.count = Math.max(p.count, it.count); if (how === 'Id') p.how = 'Id'; perEntry.set(id, p);
  }
  for (const [id, p] of perEntry) {
    const w = touch(id); w[kind] += p.count; w.matches.add(p.how); w.quelle.add(sc.scope);
    if (kind === 'vorlage') w.templates[sc.scope.replace('template:', '')] = p.count;
  }
}
// model names (snapshot 2): scope not stored in the data, read as world
const modelsUnmatched = [];
const placeholders = [];
for (const [name, count] of Object.entries(modelSnap.models ?? {})) {
  if (/^placeholder-/.test(name)) { placeholders.push({name, count}); continue; }
  const hit = entryByName(name);
  const id = hit ? hit.id : entryBySlug(slug(name));
  if (id) { const w = touch(id); w.modellname = (w.modellname || 0) + count; w.matches.add('Namens-Treffer'); w.quelle.add('Modellname (Schnappschuss 2)'); }
  else modelsUnmatched.push({name, count});
}
const worldOf = (e) => {
  const w = world.get(e.key);
  if (!w) return {state: 'nicht', count: 0, match: null, detail: 'nicht im Schnappschuss gefunden'};
  const count = w.modellname || w.welt;
  const matchIsId = w.matches.has('Id');
  const match = matchIsId ? 'Id' : [...w.matches][0];
  if (count > 0) return {state: 'welt', count, match, templates: w.templates, detail: `in der Welt (${count})`};
  if (w.vorlage > 0) return {state: 'vorlage', count: w.vorlage, match, templates: w.templates, detail: 'nur als Vorlage'};
  if (w.laufzeit > 0) return {state: 'laufzeit', count: w.laufzeit, match, templates: w.templates, detail: 'nur zur Laufzeit'};
  return {state: 'nicht', count: 0, match: null, detail: 'nicht im Schnappschuss gefunden'};
};

// ---------------------------------------------------------------- built weapons without a catalogue entry
const usedBase = new Set();
for (const e of entries.values()) if (!e.nonModel) for (const x of blendFor(e).files) usedBase.add(path.basename(x, '.blend'));
for (const k of extraWeaponEntries(blends, usedBase)) {
  entries.set(k, {id: k, key: k, catalogCategory: 'weapon', inCatalog: false, summary: 'Blender-Datei einer gebauten Waffe, noch ohne Katalogeintrag', realms: [], spec: null, ids: [], supersededBy: null, branches: [], planned: false, licence: 'unbekannt'});
}

// ---------------------------------------------------------------- assemble
const out = [];
for (const e of entries.values()) {
  const cat = categoryOf(e);
  const codeHits = [...new Set(e.ids.filter(i => codeIds.has(i.id)).flatMap(i => codeIds.get(i.id)))].slice(0, 3);
  const bl = e.nonModel ? {state: 'nicht-zutreffend', files: []} : blendFor(e);
  // A kit piece lives in a kit bundle upload; which piece belongs to which bundle upload is not recorded anywhere.
  const kitPiece = !e.nonModel && (/^kit/.test(bl.state) || (e.spec && path.basename(e.spec, '.json') !== e.id));
  const karte = e.nonModel ? {state: 'nicht-zutreffend', count: 0, detail: 'Textur/Audio/Effekt: nicht aus Schnappschuss ableitbar'} : worldOf(e);
  const roblox = (() => {
    const modelLike = e.ids.filter(i => i.type === 'Model' || i.type === 'Mesh');
    const cur = modelLike.filter(i => i.state === 'current');
    if (e.nonModel) { const c = e.ids.filter(i => i.state === 'current'); return {state: c.length ? 'ja' : e.ids.length ? 'nur-ersetzt' : 'nein', ids: e.ids}; }
    if (cur.length) return {state: 'ja', ids: e.ids};
    if (modelLike.length) return {state: 'nur-ersetzt', ids: e.ids, note: 'alle Ids als ersetzt (superseded) geführt'};
    if (kitPiece && !e.ids.length) return {state: 'unbekannt', ids: e.ids, note: 'Kit-Stück ohne eigene Roblox-Id; die Zuordnung Stück -> Bündel-Upload ist nirgends erfasst'};
    // In the place but no recorded id: it was uploaded somehow (kit bundle), we just do not know which upload.
    if ((karte.state === 'welt' || karte.state === 'vorlage') && !e.ids.length) return {state: 'unbekannt', ids: e.ids, note: 'steht in der Karte, aber ohne erfasste Roblox-Id'};
    return {state: 'nein', ids: e.ids};
  })();
  out.push({
    id: e.id, kategorie: cat, katalogKategorie: e.catalogCategory, imKatalog: e.inCatalog, nurBranch: !e.inCatalog && e.branches.length ? e.branches : undefined,
    zusammenfassung: e.summary, voelker: e.realms, lizenz: e.licence, ersetztDurch: e.supersededBy ?? undefined, gruppe: e.group, fruehere: e.altNames, geplant: (e.planned && !e.ids.length && bl.state === 'nein') || undefined, spielcode: {genutzt: codeHits.length > 0, dateien: codeHits},
    blender: bl, roblox, karte,
  });
}
out.sort((a, b) => CATS.indexOf(a.kategorie) - CATS.indexOf(b.kategorie) || a.id.localeCompare(b.id));

// placeholders: replacement only when the names clearly correspond
const norm = s => slug(s).replace(/^env-/, '').replace(/^(surprise|veg)-/, '');
const REALM = {dwa: 'dwarf', hum: 'human', orc: 'orc', elf: 'elf'};
const phOut = placeholders.sort((a, b) => b.count - a.count).map(p => {
  const core = slug(p.name).replace(/^placeholder-/, '');
  const alt = new Set([core]);
  const m = /^(dwa|hum|orc|elf)-(.+)$/.exec(core); if (m) { alt.add(`${REALM[m[1]]}-${m[2]}`); alt.add(m[2]); }
  const cands = out.filter(o => !o.id.startsWith('placeholder') && o.roblox.state === 'ja' && !o.roblox.ids.every(i => i.type === 'Image') && (() => {
    const n = norm(o.id); const n2 = n.replace(/^(greenvale|ashlands|ironpeak|silverwood|hum|orc|dwa|elf|human|dwarf)-/, '');
    return [n, n2].some(x => alt.has(x));
  })()).map(o => ({id: o.id, kategorie: o.kategorie, robloxIds: o.roblox.ids.filter(i => i.type !== 'Image' && i.state === 'current').map(i => i.id), inDerWelt: o.karte.count}));
  return {name: p.name, anzahl: p.count, moeglicheErsetzung: cands};
});

// unmatched lists
const usedBlend = new Set();
for (const e of out) for (const f of e.blender.files) usedBlend.add(path.basename(f, '.blend'));
const blenderOhneKatalog = [...blends.entries()].filter(([k]) => !usedBlend.has(k)).map(([k, v]) => ({datei: k, orte: [...new Set(v.map(x => x.wt))]})).sort((a, b) => a.datei.localeCompare(b.datei));
const groupSnap = (list) => { const m = new Map(); for (const u of list) { const k = `${u.scope ?? 'Modell'}|${u.name}`; const c = m.get(k) ?? {scope: u.scope ?? 'Modellname', name: u.name, anzahl: 0, meshIds: []}; c.anzahl += u.count; if (u.meshId && c.meshIds.length < 3) c.meshIds.push(u.meshId); m.set(k, c); } return [...m.values()].sort((a, b) => b.anzahl - a.anzahl); };
const unmatchedSnap = groupSnap(snapUnmatched).concat(groupSnap(modelsUnmatched.map(x => ({...x}))));
const robloxOhneKatalog = out.filter(e => !e.imKatalog && !e.nurBranch && e.roblox.ids.length && !e.gruppe).map(e => ({name: e.id, ids: e.roblox.ids.map(i => i.id), kategorie: e.kategorie}));

// summary per category
const countBy = (list, f) => list.filter(f).length;
const summary = {};
for (const c of CATS) {
  const l = out.filter(e => e.kategorie === c);
  const model = l.filter(e => e.blender.state !== 'nicht-zutreffend');
  summary[c] = {
    gesamt: l.length,
    blender: {ja: countBy(l, e => e.blender.state === 'ja'), imKit: countBy(l, e => e.blender.state === 'kit'), nurAndererOrdner: countBy(l, e => /anderer/.test(e.blender.state)), nein: countBy(l, e => e.blender.state === 'nein'), nichtZutreffend: l.length - model.length},
    roblox: {ja: countBy(l, e => e.roblox.state === 'ja'), nurErsetzt: countBy(l, e => e.roblox.state === 'nur-ersetzt'), nein: countBy(l, e => e.roblox.state === 'nein'), unbekannt: countBy(l, e => e.roblox.state === 'unbekannt')},
    karte: {welt: countBy(l, e => e.karte.state === 'welt'), vorlage: countBy(l, e => e.karte.state === 'vorlage'), laufzeit: countBy(l, e => e.karte.state === 'laufzeit'), nicht: countBy(l, e => e.karte.state === 'nicht'), nichtZutreffend: countBy(l, e => e.karte.state === 'nicht-zutreffend')},
    imSpielcode: countBy(l, e => e.roblox.state === 'ja' && e.spielcode.genutzt),
    hochgeladenNichtGenutzt: countBy(l, e => e.roblox.state === 'ja' && e.karte.state === 'nicht' && !e.spielcode.genutzt),
    nurBlender: countBy(l, e => (e.blender.state === 'ja' || e.blender.state === 'kit') && e.roblox.state === 'nein'),
  };
}
const phTotal = phOut.reduce((s, p) => s + p.anzahl, 0);
const result = {
  erzeugt: new Date().toISOString(),
  schnappschuss: {version: snap.version, datum: snap.date, place: snap.place, bereiche: snap.scopes.map(s => ({bereich: s.scope, eintraege: s.items.length, deklariert: s.declared})), hinweis: 'Schnappschuss 1 liefert Mesh-Ids und (gekürzte) Mesh-Namen je Bereich; Schnappschuss 2 liefert Modellnamen mit Anzahl (Bereich nicht gespeichert, als Welt gelesen).'},
  arbeitsordner: worktrees,
  zusammenfassung: summary,
  platzhalter: {arten: phOut.length, instanzenInDerWelt: phTotal, liste: phOut},
  nichtZugeordnet: {blenderOhneKatalog, robloxOhneKatalog, schnappschussOhneKatalog: unmatchedSnap},
  eintraege: out,
};
  fs.mkdirSync(OUT, {recursive: true});
  fs.writeFileSync(path.join(OUT, 'katalog.json'), JSON.stringify(result, null, 1));
  console.log(`Eintraege: ${out.length} | Schnappschuss v${snap.version} ${snap.date} | Ordner: ${worktrees.length}`);
  for (const c of CATS) { const s = summary[c]; console.log(`${c.padEnd(18)} gesamt ${String(s.gesamt).padStart(4)} | Blender ja ${s.blender.ja} kit ${s.blender.imKit} anderer ${s.blender.nurAndererOrdner} nein ${s.blender.nein} | Roblox ja ${s.roblox.ja} ersetzt ${s.roblox.nurErsetzt} unbekannt ${s.roblox.unbekannt} nein ${s.roblox.nein} | Karte welt ${s.karte.welt} vorlage ${s.karte.vorlage} laufzeit ${s.karte.laufzeit} nicht ${s.karte.nicht} n/a ${s.karte.nichtZutreffend} | hochgel.&ungenutzt ${s.hochgeladenNichtGenutzt} nurBlender ${s.nurBlender}`); }
  console.log(`Platzhalter: ${phOut.length} Arten, ${phTotal} Objekte; mit Ersatz: ${phOut.filter(p => p.moeglicheErsetzung.length).length}`);
  console.log(`Nicht zugeordnet: Blender ${blenderOhneKatalog.length}, Roblox ${robloxOhneKatalog.length}, Schnappschuss ${unmatchedSnap.length}`);
  return result;
}

// ---------------------------------------------------------------- html
export function renderHtml(result, pics) {
  const slim = result.eintraege.map(e => {
    const p = pics.picks.get(e.id) ?? {};
    return {i: e.id, c: e.kategorie, k: e.katalogKategorie, s: e.zusammenfassung, v: e.voelker, l: e.lizenz, x: e.ersetztDurch, b: e.blender.state, bf: e.blender.files, bn: e.blender.note, r: e.roblox.state, ri: e.roblox.ids.map(i => [i.type, i.id, i.state, i.nameMatch ? 1 : 0, i.name]), w: e.karte.state, wc: e.karte.count, wm: e.karte.match, wt: e.karte.templates, br: e.nurBranch, gp: e.geplant ? 1 : 0, an: e.fruehere ?? [], cd: e.spielcode?.genutzt ? 1 : 0, cf: e.spielcode?.dateien ?? [], nk: e.imKatalog ? 0 : 1,
      dp: p.di ?? -1, dc: p.d?.caption ?? '', dr: p.d?.reason ?? null, bp: p.bi ?? -1, bd: p.b?.date ?? null, bw: p.b?.workbench ? 1 : 0, rp: p.ri ?? -1, rl: p.r?.labels ?? [], rr: p.r?.reason ?? null, rid: p.r?.id ?? null, ig: p.gi ?? -1, gq: p.g?.quelle ?? null, gn: p.g?.note ?? '', gd: p.g?.date ?? null};
  });
  const sn = result.schnappschuss;
  const data = {gl: INGAME_SOURCES, meta: {version: sn.version, datum: sn.datum, place: sn.place, erzeugt: result.erzeugt}, cats: CATS, summary: result.zusammenfassung, ph: result.platzhalter, nz: result.nichtZugeordnet, e: slim};
  return `<!doctype html><html lang="de"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Eldoria Asset-Übersicht</title>
<style>
:root{--bg:#14161a;--fg:#e8e6df;--mu:#9aa0a6;--card:#1e2127;--ok:#4caf50;--mid:#e0a030;--no:#d9534f;--ln:#2f343c}
*{box-sizing:border-box}body{margin:0;font:15px/1.4 system-ui,sans-serif;background:var(--bg);color:var(--fg)}
header{padding:14px 12px;background:#0e1013;border-bottom:1px solid var(--ln)}h1{margin:0 0 4px;font-size:20px}h2{font-size:17px;margin:22px 12px 8px}
.sub{color:var(--mu);font-size:13px}.tiles{display:grid;grid-template-columns:repeat(auto-fill,minmax(210px,1fr));gap:8px;padding:12px}
.tile{background:var(--card);border:1px solid var(--ln);border-radius:8px;padding:10px;cursor:pointer}.tile.sel{outline:2px solid #6ea8fe}.tile b{font-size:16px}
.tile .n{font-size:26px;font-weight:700}.tile div{font-size:13px;color:var(--mu)}.tile span{color:var(--fg)}
.cov{padding:8px 12px;font-size:14px;color:var(--fg);background:#10131a;border-bottom:1px solid var(--ln)}.cov b{color:#9ecbff}
.bar{display:flex;gap:6px;flex-wrap:wrap;padding:0 12px 8px;position:sticky;top:0;background:var(--bg);z-index:3;padding-top:8px}
.bar input,.bar select{background:var(--card);color:var(--fg);border:1px solid var(--ln);border-radius:6px;padding:8px;font-size:15px}.bar input{flex:1;min-width:160px}
.p{display:inline-block;padding:1px 7px;border-radius:10px;font-size:12px;border:1px solid}.ok{color:var(--ok);border-color:var(--ok)}.mid{color:var(--mid);border-color:var(--mid)}.no{color:var(--no);border-color:var(--no)}.na{color:var(--mu);border-color:var(--ln)}
code{font-size:12px;color:#b9c4d0;word-break:break-all}s{color:var(--mu)}details{margin:0 12px 8px;background:var(--card);border:1px solid var(--ln);border-radius:8px;padding:8px}summary{cursor:pointer;font-weight:600}
.small{font-size:12px;color:var(--mu)}
.cards{display:grid;grid-template-columns:repeat(auto-fill,minmax(340px,1fr));gap:10px;padding:0 12px}
.card{background:var(--card);border:1px solid var(--ln);border-radius:8px;padding:8px;min-width:0}.card h3{margin:0 0 2px;font-size:15px;word-break:break-all}
.pics{display:flex;gap:6px;margin:6px 0}.pics figure{flex:1;margin:0;min-width:0}.pics .im{aspect-ratio:1;background:#2a2d33;border-radius:6px;display:flex;align-items:center;justify-content:center;text-align:center;overflow:hidden;color:var(--mu);font-size:13px;padding:4px}
.pics img{width:100%;height:100%;object-fit:contain;cursor:zoom-in;display:block}.pics figcaption{font-size:11px;color:var(--mu);margin-top:2px}.lab{color:var(--mid)}
.more{display:block;margin:12px auto;padding:10px 22px;font-size:15px;background:var(--card);color:var(--fg);border:1px solid #6ea8fe;border-radius:8px}
#zoom{position:fixed;inset:0;background:rgba(0,0,0,.88);z-index:10;display:none;align-items:center;justify-content:center;flex-direction:column;padding:10px}#zoom img{max-width:100%;max-height:82vh;border-radius:8px;background:#2a2d33}#zoom div{color:#ddd;margin-top:8px;font-size:14px;text-align:center}
table{width:100%;border-collapse:collapse}th,td{text-align:left;padding:6px 8px;border-bottom:1px solid var(--ln);vertical-align:top;font-size:13px}th{background:#0e1013;font-size:12px}.sc{overflow-x:auto}
@media(max-width:700px){thead{display:none}tr{display:block;margin:8px 0;background:var(--card);border:1px solid var(--ln);border-radius:8px;padding:6px}td{display:block;border:0;padding:3px 6px}td::before{content:attr(data-l) ": ";color:var(--mu)}.cards{grid-template-columns:1fr}.bar{position:static}.bar select{flex:1 1 45%;min-width:0}.tiles{grid-template-columns:1fr 1fr}}
</style></head><body>
<header><h1>Eldoria – Asset-Übersicht</h1><div class="sub" id="meta"></div><div class="sub">Je Karte drei Bilder: links das <b>Designbild</b> (Ausschnitt aus dem Design-Blatt, nur wo zugeordnet), in der Mitte das <b>Blender-Bild</b>, rechts das <b>Spielbild</b> („Spiel“). Drei getrennte Spalten: <b>Blender-Quelle</b> (.blend-Datei liegt wirklich auf der Platte), <b>In Roblox hochgeladen</b> (Model-/Mesh-Id bekannt), <b>In der Karte</b> (nur aus dem Schnappschuss). <b>Im Spielcode genutzt</b>: die Roblox-Id steht im Code unter src/ (Stand origin/main); das ist unabhängig von der Karte. <b>Roblox „unbekannt“</b>: Kit-Stück ohne eigene Id – die Kit-Stücke wurden als Bündel hochgeladen, welches Stück in welchem Bündel steckt, ist nirgends erfasst; „nicht hochgeladen“ ist daher nicht belegt. <b>Bilder</b>: links der Blender-Render (nur bei exakt gleichem Namen oder bei einer von Hand geprüften Zuordnung), rechts das Spielbild aus dem Ordner ingame\\ (nur bei exakt gleichem Namen; Herkunft „in der Welt“ oder „Studio-Ansicht“ laut quellen.json). Gibt es noch kein Spielbild, steht rechts ersatzweise das öffentliche Roblox-Vorschaubild, deutlich als solches beschriftet – <b>kein Spielbild</b>; Farben und Texturen können dort anders aussehen.</div></header>
<div class="cov" id="cov"></div>
<div class="tiles" id="tiles"></div>
<div class="bar"><input id="q" type="search" placeholder="Suchen (Name, Id, Volk, Lizenz)"><select id="fp"><option value="">Bilder: alle</option><option value="both">Blender- und Spielbild vorhanden</option><option value="nog">ohne Spielbild</option><option value="nob">ohne Blender-Bild</option><option value="none">ohne Blender- und ohne Spielbild</option></select><select id="fb"><option value="">Blender: alle</option><option value="ja">Blender: Datei vorhanden</option><option value="kit">Blender: nur in Kit-Datei</option><option value="nur-anderer-ordner">Blender: nur anderer Ordner</option><option value="nein">Blender: keine Datei</option></select><select id="fr"><option value="">Roblox: alle</option><option value="ja">Roblox: hochgeladen</option><option value="nur-ersetzt">Roblox: nur ersetzte Ids</option><option value="unbekannt">Roblox: unbekannt (Kit-Stück ohne Id)</option><option value="nein">Roblox: nicht hochgeladen</option></select><select id="fw"><option value="">Karte: alle</option><option value="welt">Karte: in der Welt</option><option value="vorlage">Karte: nur Vorlage</option><option value="laufzeit">Karte: nur Laufzeit</option><option value="nicht">Karte: nicht gefunden</option></select><select id="fx"><option value="">Zusatz: alle</option><option value="unused">hochgeladen, weder in der Karte noch im Spielcode</option><option value="incode">im Spielcode genutzt</option><option value="nomap">hochgeladen, nicht in der Karte</option><option value="bonly">nur in Blender, nicht hochgeladen</option><option value="nocat">ohne Katalogeintrag</option><option value="match">Namens-Treffer</option></select></div>
<div class="small" id="cnt" style="padding:6px 12px"></div>
<div class="cards" id="rows"></div><button class="more" id="more" style="display:none"></button>
<div id="zoom"><img alt=""><div></div></div>
<h2>Platzhalter in der Welt</h2><div id="ph"></div>
<h2>Nicht zugeordnet</h2><div id="nz"></div>
<script id="d" type="application/json">${JSON.stringify(data).replace(/</g, '\\u003c')}</script>
<script id="p" type="application/json">${JSON.stringify(pics.b64)}</script>
<script>
const D=JSON.parse(document.getElementById('d').textContent);const P=JSON.parse(document.getElementById('p').textContent);const $=id=>document.getElementById(id);let cat='',shown=40,list=[];const STEP=40;
const esc=s=>String(s??'').replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
$('meta').textContent='Karte: Stand v'+D.meta.version+' – Schnappschuss Version '+D.meta.version+' vom '+D.meta.datum+' (Place '+D.meta.place+'), Auswertung '+D.meta.erzeugt.slice(0,10);
const pill=(t,c)=>'<span class="p '+c+'">'+esc(t)+'</span>';
const BL={ja:['Datei vorhanden','ok'],kit:['nur Kit-Datei','mid'],'nur-anderer-ordner':['nur anderer Ordner','mid'],'kit-anderer-ordner':['Kit, anderer Ordner','mid'],nein:['keine Datei','no'],'nicht-zutreffend':['–','na']};
const RB={ja:['hochgeladen','ok'],'nur-ersetzt':['nur ersetzte Ids','mid'],unbekannt:['unbekannt (keine Id erfasst)','mid'],nein:['nicht hochgeladen','no']};
const GQ=D.gl;
const WL={welt:['in der Welt','ok'],vorlage:['nur Vorlage','mid'],laufzeit:['nur Laufzeit','mid'],nicht:['nicht im Schnappschuss','no'],'nicht-zutreffend':['–','na']};
(function(){const n=D.e.length,g=D.e.filter(e=>e.ig>=0),q=k=>g.filter(e=>e.gq===k).length,bl=D.e.filter(e=>e.bp>=0).length,dg=D.e.filter(e=>e.dp>=0).length,ro=D.e.filter(e=>e.ig<0&&e.rp>=0).length;$('cov').innerHTML='Bei <b>'+n+'</b> Einträgen: Designbild <b>'+dg+'</b>, Blender-Bild <b>'+bl+'</b>, Spielbild <b>'+g.length+'</b> (in der Welt '+q('welt')+', Studio-Ansicht '+q('studio')+', Herkunft nicht angegeben '+q('unbekannt')+'), nur Roblox-Vorschau ersatzweise <b>'+ro+'</b>, <b>ohne Spielbild '+(n-g.length)+'</b>.'})();
function tiles(){$('tiles').innerHTML='<div class="tile'+(cat?'':' sel')+'" data-c=""><b>Alle</b><div class="n">'+D.e.length+'</div></div>'+D.cats.map(c=>{const s=D.summary[c];const l=D.e.filter(e=>e.c===c);const bi=l.filter(e=>e.bp>=0).length,gi=l.filter(e=>e.ig>=0).length;return '<div class="tile'+(cat===c?' sel':'')+'" data-c="'+esc(c)+'"><b>'+esc(c)+'</b><div class="n">'+s.gesamt+'</div><div>Bilder: <span>'+bi+'</span> Blender, <span>'+gi+'</span> Spielbild, <span>'+(l.length-gi)+'</span> ohne Spielbild</div><div>Blender: <span>'+s.blender.ja+'</span> (+'+s.blender.imKit+' im Kit, '+s.blender.nurAndererOrdner+' anderer Ordner)</div><div>Roblox: <span>'+s.roblox.ja+'</span> hochgeladen, '+s.roblox.nurErsetzt+' nur ersetzt, '+s.roblox.unbekannt+' unbekannt, '+s.roblox.nein+' nicht</div><div>Karte: <span>'+s.karte.welt+'</span> Welt, '+s.karte.vorlage+' Vorlage, '+s.karte.laufzeit+' Laufzeit</div><div>im Spielcode genutzt: <span>'+s.imSpielcode+'</span></div><div>hochgeladen, weder in Karte noch im Spielcode: <span>'+s.hochgeladenNichtGenutzt+'</span></div>'+(l.some(e=>e.gp)?'<div>davon geplant: <span>'+l.filter(e=>e.gp).length+'</span></div>':'')+'</div>'}).join('');
document.querySelectorAll('.tile').forEach(t=>t.onclick=()=>{cat=t.dataset.c;tiles();draw()})}
const io='IntersectionObserver' in window?new IntersectionObserver(es=>es.forEach(x=>{if(x.isIntersecting){const i=x.target;io.unobserve(i);i.decoding='async';i.src='data:image/jpeg;base64,'+P[+i.dataset.p]}}),{rootMargin:'400px'}):null;
function slot(idx,cap,labels,none,alt,tip){let inner;if(idx>=0)inner='<img data-p="'+idx+'" alt="'+esc(alt)+'" data-cap="'+esc(cap)+'">';else inner=esc(none);return '<figure><div class="im">'+inner+'</div><figcaption'+(tip?' title="'+esc(tip)+'"':'')+'>'+esc(cap)+(labels.length?' <span class="lab">'+labels.map(esc).join(' · ')+'</span>':'')+'</figcaption></figure>'}
function card(e){const b=BL[e.b]||['?','na'],r=RB[e.r]||['?','na'],w=WL[e.w]||['?','na'];
const bl=[];if(e.bp>=0){if(e.bw)bl.push('Workbench-Vorschau');if(e.bd)bl.push('Render vom '+e.bd)}
const rl=e.rl.slice();
const ids=e.ri.map(i=>'<div>'+(i[2]==='superseded'?'<s>':'')+esc(i[0])+' <code>'+esc(i[1])+'</code>'+(i[2]==='superseded'?'</s> ersetzt':'')+(i[3]?' <span class="small">(Namens-Treffer)</span>':'')+(i[4]?' <span class="small">'+esc(i[4])+'</span>':'')+'</div>').join('');
return '<div class="card"><h3>'+esc(e.i)+(e.nk?' <span class="small">(kein Katalogeintrag)</span>':'')+(e.an.length?' <span class="small">(auch: '+esc(e.an.join(', '))+')</span>':'')+(e.gp?' <span class="lab">geplant</span>':'')+(e.br?' <span class="small">(nur Branch: '+esc(e.br.join(', '))+')</span>':'')+'</h3><div class="small">'+esc(e.c)+(e.s?' – '+esc(e.s.slice(0,120)):'')+(e.x?' – ersetzt durch '+esc(e.x):'')+'</div>'
+'<div class="pics">'+slot(e.dp,'Design',[],e.dr||'kein Designbild',e.i+' Design',e.dc)+slot(e.bp,'Blender-Render',bl,'kein Bild',e.i+' Blender')+(e.ig>=0?slot(e.ig,'Spiel: '+(GQ[e.gq]||GQ.unbekannt),e.gd?['Bild vom '+e.gd]:[],'kein Bild',e.i+' Spiel',e.gn):e.rp>=0?slot(e.rp,'Spiel: Roblox-Vorschau (kein Spielbild)',rl,'kein Bild',e.i+' Roblox'):slot(-1,'Spiel',[],'kein Bild',''))+'</div>'
+'<div style="margin-top:4px">'+pill(b[0],b[1])+' '+pill(r[0],r[1])+' '+pill(w[0]+(e.wc?' ('+e.wc+')':''),w[1])+'</div>'
+(e.bf.length?'<div class="small">'+esc(e.bf[0])+'</div>':'')+(e.bn?'<div class="small">'+esc(e.bn)+'</div>':'')+(e.cd?'<div class="small">im Spielcode genutzt: '+esc(e.cf.join(', '))+'</div>':'')+ids+(e.wm?'<div class="small">Karte: '+esc(e.wm)+(e.wt&&Object.keys(e.wt).length?', Vorlage: '+esc(Object.keys(e.wt).join(', ')):'')+'</div>':'')+'<div class="small">'+esc((e.l||'unbekannt').slice(0,110))+'</div></div>'}
function show(){$('cnt').textContent=list.length+' von '+D.e.length+' Einträgen, '+Math.min(shown,list.length)+' angezeigt';
$('rows').innerHTML=list.slice(0,shown).map(card).join('');document.querySelectorAll('#rows img[data-p]').forEach(i=>io?io.observe(i):(i.src='data:image/jpeg;base64,'+P[+i.dataset.p]));
const m=$('more');if(list.length>shown){m.style.display='block';m.textContent='mehr anzeigen (noch '+(list.length-shown)+')'}else m.style.display='none'}
function draw(){const q=$('q').value.toLowerCase().trim(),fb=$('fb').value,fr=$('fr').value,fw=$('fw').value,fx=$('fx').value,fp=$('fp').value;
list=D.e.filter(e=>(!cat||e.c===cat)&&(!fp||(fp==='both'&&e.bp>=0&&e.ig>=0)||(fp==='nob'&&e.bp<0)||(fp==='nog'&&e.ig<0)||(fp==='none'&&e.bp<0&&e.ig<0))&&(!fb||e.b===fb)&&(!fr||e.r===fr)&&(!fw||e.w===fw)&&(!fx||(fx==='unused'&&e.r==='ja'&&e.w==='nicht'&&!e.cd)||(fx==='incode'&&e.cd)||(fx==='nomap'&&e.r==='ja'&&e.w==='nicht')||(fx==='bonly'&&(e.b==='ja'||e.b==='kit')&&e.r==='nein')||(fx==='nocat'&&e.nk)||(fx==='match'&&(e.wm||'').startsWith('Namens')))&&(!q||(e.i+' '+(e.s||'')+' '+(e.an||[]).join(' ')+' '+(e.v||[]).join(' ')+' '+e.l+' '+e.ri.map(i=>i[1]).join(' ')).toLowerCase().includes(q)));
shown=STEP;show()}
$('more').onclick=()=>{shown+=STEP;show()};
$('rows').onclick=ev=>{const i=ev.target.closest('img');if(!i||!i.src)return;const z=$('zoom');z.querySelector('img').src=i.src;z.querySelector('div').textContent=i.closest('.card').querySelector('h3').textContent+' – '+i.dataset.cap;z.style.display='flex'};
$('zoom').onclick=()=>{$('zoom').style.display='none'};
['q','fp','fb','fr','fw','fx'].forEach(i=>$(i).oninput=draw);tiles();draw();
$('ph').innerHTML='<details open><summary>'+D.ph.arten+' Arten, '+D.ph.instanzenInDerWelt+' Platzhalter-Objekte in der Welt</summary><table><thead><tr><th>Platzhalter</th><th>Anzahl</th><th>Möglicher Ersatz (nur bei klar passendem Namen)</th></tr></thead><tbody>'+D.ph.liste.map(p=>'<tr><td data-l="Platzhalter">'+esc(p.name)+'</td><td data-l="Anzahl">'+p.anzahl+'</td><td data-l="Ersatz">'+(p.moeglicheErsetzung.length?p.moeglicheErsetzung.map(c=>esc(c.id)+' <code>'+esc(c.robloxIds.join(', '))+'</code>').join('<br>'):'<span class="small">kein klar passender hochgeladener Treffer</span>')+'</td></tr>').join('')+'</tbody></table></details>';
const nz=D.nz;const li=(a,f)=>a.length?'<ul>'+a.slice(0,300).map(f).map(x=>'<li>'+x+'</li>').join('')+'</ul>'+(a.length>300?'<div class="small">… '+(a.length-300)+' weitere nur in katalog.json</div>':''):'<div class="small">keine</div>';
$('nz').innerHTML='<details><summary>Blender-Dateien ohne Katalogeintrag ('+nz.blenderOhneKatalog.length+')</summary>'+li(nz.blenderOhneKatalog,x=>esc(x.datei)+' <span class="small">'+esc(x.orte.join(', '))+'</span>')+'</details><details><summary>Roblox-Ids ohne Katalogeintrag ('+nz.robloxOhneKatalog.length+')</summary>'+li(nz.robloxOhneKatalog,x=>esc(x.name)+' <code>'+esc(x.ids.join(', '))+'</code> <span class="small">'+esc(x.kategorie)+'</span>')+'</details><details><summary>Im Schnappschuss, aber keinem Katalogeintrag zugeordnet ('+nz.schnappschussOhneKatalog.length+')</summary>'+li(nz.schnappschussOhneKatalog,x=>esc(x.name)+' – '+x.anzahl+'× <span class="small">'+esc(x.scope)+'</span>')+'</details>';
</script></body></html>`;
}

// ---------------------------------------------------------------- main
async function main() {
const result = FROM ? readJson(FROM) : collect();
if (!Array.isArray(result.eintraege)) { console.error('--from: keine eintraege in der Datei'); process.exit(1); }
fs.mkdirSync(OUT, {recursive: true});
const cacheDir = path.join(OUT, 'cache');
const pics = await buildPictures(result.eintraege, {projects: PICT_PROJECTS, cacheDir, network: !NO_NETWORK, ingameDir: path.join(OUT, 'ingame'), designCatalog: path.join(ROOT, 'assets', 'catalog', 'catalog-pictures.json'), designRoot: path.join(os.homedir(), 'Documents', 'EldoriaBackup')});
const html = renderHtml(result, pics);
fs.writeFileSync(path.join(OUT, 'katalog.html'), html);
// match table (relative paths only), for review
const mapping = {};
for (const [id, p] of pics.picks) mapping[id] = {blender: p.b ? {wt: p.b.wt, datei: p.b.src.split(/[\\/]assets[\\/]previews[\\/]/)[1]?.replaceAll('\\', '/'), datum: p.b.date, workbench: p.b.workbench} : null, roblox: {id: p.r.id, hinweise: p.r.labels, grund: p.r.reason, bild: p.ri >= 0}, spielbild: p.g ? {datei: path.basename(p.g.src), quelle: p.g.quelle, datum: p.g.date} : null};
fs.writeFileSync(path.join(cacheDir, 'zuordnung.json'), JSON.stringify(mapping, null, 1));
const n = result.eintraege.length;
const has = e => ({b: (pics.picks.get(e.id)?.bi ?? -1) >= 0, g: (pics.picks.get(e.id)?.gi ?? -1) >= 0, r: (pics.picks.get(e.id)?.ri ?? -1) >= 0});
const cnt = list => { const c = {blender: 0, spielbild: 0, ohneSpielbild: 0, nurRobloxErsatz: 0, ohneJedesBild: 0}; for (const e of list) { const h = has(e); if (h.b) c.blender++; if (h.g) c.spielbild++; else { c.ohneSpielbild++; if (h.r) c.nurRobloxErsatz++; else if (!h.b) c.ohneJedesBild++; } } return c; };
console.log(`Bilder gesamt (${n}):`, JSON.stringify(cnt(result.eintraege)));
for (const c of CATS) console.log(`  ${c.padEnd(18)}`, JSON.stringify(cnt(result.eintraege.filter(e => e.kategorie === c))));
console.log(`Spielbilder: ${pics.stats.ingame}; Dateien ohne Eintrag: ${pics.stats.ingameUnmatched.length}`);
console.log('Roblox ohne Bild nach Grund:', JSON.stringify(pics.stats.noImageReasons));
console.log('Platzhalter-Gruppen (gleicher Hash):', JSON.stringify(pics.stats.placeholderGroups));
console.log(`HTML: ${(html.length / 1048576).toFixed(2)} MB, eingebettete Bilder: ${pics.b64.length}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(path.resolve(process.argv[1])).href) await main();
