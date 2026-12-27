// Pictures for the asset overview page: one Blender render and one Roblox thumbnail per catalogue entry.
// Pure picking functions (tested in tests/asset-pictures.test.mjs) plus scan / fetch / cache / embed helpers.
// Rule of the page: a wrong picture is worse than none, so every pick is exact-match only and every doubt means "kein Bild".
// No dependencies. Network use: only https://thumbnails.roblox.com/v1/assets (asset ids only, no cookies) and the image URLs it returns.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {fileURLToPath} from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const lc = s => String(s).toLowerCase();

// ---------------------------------------------------------------- manual corrections (explicit, hand-written)
// entry id -> preview path relative to <root>/assets/previews. Only files that were opened and show exactly that model.
export const BLENDER_ALIASES = {
  'planned-weapon-d12': 'eldoria-weapon-hammer-dwarf-forgehammer-v1/icon-512.png',
  'planned-weapon-e12': 'eldoria-weapon-hammer-elf-briarclub-v1/icon-512.png',
  'planned-weapon-g08': 'eldoria-weapon-hammer-goblin-nailclub-v1/icon-512.png',
  'planned-weapon-o11': 'eldoria-weapon-hammer-orc-spikedclub-v1/icon-512.png',
  'planned-weapon-h04': 'eldoria-weapon-rapier-v3/icon-512.png',
  'planned-weapon-t05': 'eldoria-weapon-spear-ogre-v1/icon-512.png',
  'planned-weapon-l04': 'eldoria-weapon-spear-stormcaller-v1/icon-512.png',
  'planned-weapon-o15': 'eldoria-weapon-staff-orc-druid-v1/three-quarter.png',
  'planned-weapon-o14': 'eldoria-weapon-bow-orc-hornbow-v1/front.png',
  'planned-weapon-d14': 'eldoria-weapon-crossbow-dwarf-heavy-v1/three-quarter.png',
};
// entry id -> reason. Pictures that were seen on a contact sheet and do NOT show the entry.
export const EXCLUDE_BLENDER = {};
export const EXCLUDE_ROBLOX = {};

// ---------------------------------------------------------------- Blender pick (pure)
export const RENDER_ORDER = ['three-quarter.png', 'front.png', 'standing-three-quarter.png', 'standing-front.png'];

// names: array of file names; returns the chosen name (original case) or null
export function pickFromFiles(names) {
  const low = names.map(lc);
  for (const o of RENDER_ORDER) { const i = low.indexOf(o); if (i >= 0) return names[i]; }
  return null;
}

// cands: [{kind:'dir', base, abs, files:[{name,mtime}], workbench:[{name,mtime}]} | {kind:'file', base, abs, mtime}]
// base = lower-case basename (without .png for files). Exact match only: dir "id" or "eldoria-id", file "id.png".
export function pickBlender(id, cands) {
  const lid = lc(id);
  const want = new Set([lid, 'eldoria-' + lid]);
  const hits = [];
  for (const c of cands) {
    if (c.kind === 'file') { if (c.base === lid) hits.push({path: c.abs, mtime: c.mtime, workbench: false, root: c.root}); continue; }
    if (!want.has(c.base)) continue;
    const m = pickFromFiles(c.files.map(f => f.name));
    if (m) { const f = c.files.find(x => x.name === m); hits.push({path: path.join(c.abs, m), mtime: f.mtime, workbench: false, root: c.root}); continue; }
    const w = pickFromFiles((c.workbench ?? []).map(f => f.name));
    if (w) { const f = c.workbench.find(x => x.name === w); hits.push({path: path.join(c.abs, 'workbench', w), mtime: f.mtime, workbench: true, root: c.root}); }
  }
  hits.sort((a, b) => Number(a.workbench) - Number(b.workbench) || b.mtime - a.mtime);
  return hits[0] ?? null;
}

// ---------------------------------------------------------------- Roblox pick (pure)
const COLLISION = /(collision|collider|hitbox|kollision)/i;
const BUNDLE = /(^|[^a-z0-9])(kit|bundle|set|roster|pack)([^a-z0-9]|$)/i;
export const NO_MESH = 'kein Bild (nur Mesh-Id)';
export const NO_SUPERSEDED = 'kein Bild (nur ersetzte Ids)';
export const NO_AUDIO = 'kein Bild (Audio)';
export const NO_COLLISION = 'kein Bild (nur Kollisions-Id)';
export const NO_TEXTURE = 'kein Bild (nur Textur-Ids)';
export const NO_ID = 'kein Bild (keine Roblox-Id)';
export const BUNDLE_LABEL = 'Bild zeigt ein ganzes Paket';

// entry: catalogue entry from katalog.json; shared: Map(asset id -> number of entries using it)
// returns {id, labels:[...], reason:null} or {id:null, labels:[], reason}
export function pickRoblox(entry, shared = new Map()) {
  const ids = entry.roblox?.ids ?? [];
  const none = reason => ({id: null, labels: [], reason});
  if (!ids.length) return none(NO_ID);
  const cur = t => ids.filter(i => i.type === t && i.state === 'current');
  let pool;
  if (entry.kategorie === 'Effekte/Texturen') {
    pool = cur('Image');
    if (!pool.length) {
      if (ids.every(i => i.type === 'Audio')) return none(NO_AUDIO);
      if (ids.some(i => i.state === 'current')) return none(NO_AUDIO);
      return none(NO_SUPERSEDED);
    }
  } else {
    const models = cur('Model');
    pool = models.filter(i => !COLLISION.test(i.name ?? ''));
    if (!pool.length) {
      if (models.length) return none(NO_COLLISION);
      if (cur('Mesh').length) return none(NO_MESH);
      if (cur('Image').length) return none(NO_TEXTURE);
      if (cur('Audio').length) return none(NO_AUDIO);
      return none(NO_SUPERSEDED);
    }
  }
  const visual = pool.filter(i => /visual/i.test(i.name ?? ''));
  const pick = visual.length ? visual[0] : pool[0];
  const labels = [];
  const many = visual.length ? visual.length : pool.length;
  if (many > 1) labels.push(`1 von ${many}`);
  const text = `${entry.id} ${pick.name ?? ''}`;
  if (entry.kategorie !== 'Effekte/Texturen' && (BUNDLE.test(text) || entry.katalogKategorie === 'character-kit' || /^characters-/i.test(entry.id))) labels.push(BUNDLE_LABEL);
  else if ((shared.get(pick.id) ?? 0) > 1) labels.push(BUNDLE_LABEL);
  return {id: String(pick.id), labels, reason: null};
}

export function sharedIds(entries) {
  const m = new Map();
  for (const e of entries) for (const id of new Set((e.roblox?.ids ?? []).map(i => String(i.id)))) m.set(id, (m.get(id) ?? 0) + 1);
  return m;
}

// ---------------------------------------------------------------- download validation (pure)
const PNG_SIG = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
export const isPng = b => !!b && b.length > 16 && PNG_SIG.every((v, i) => b[i] === v);
// returns null when acceptable, else a short reason
export function rejectReason({state, status, contentType, bytes}) {
  if (state !== 'Completed') return `state ${state}`;
  if (status !== 200) return `http ${status}`;
  if (!/^image\//i.test(contentType ?? '')) return `content-type ${contentType ?? 'none'}`;
  if (!isPng(bytes)) return 'kein PNG';
  return null;
}

// hashes: Map(asset id -> hash). An identical hash shared by different asset ids is a placeholder -> all of them rejected.
export function duplicateHashes(hashes) {
  const by = new Map();
  for (const [id, h] of hashes) { if (!by.has(h)) by.set(h, []); by.get(h).push(id); }
  const rejected = new Map(); // id -> hash
  const groups = [];
  for (const [h, list] of by) if (list.length > 1) { groups.push({hash: h, ids: list}); for (const id of list) rejected.set(id, h); }
  return {rejected, groups};
}

// ---------------------------------------------------------------- scan (Blender renders)
export function renderRoots(projects) {
  const roots = [];
  let names = [];
  try { names = fs.readdirSync(projects); } catch { /* ignore */ }
  for (const n of names.sort()) if (/^eldoria/i.test(n) && !/backup|node_modules/i.test(n)) roots.push(path.join(projects, n));
  const wt = path.join(projects, 'eldoria', '.claude', 'worktrees');
  let ws = [];
  try { ws = fs.readdirSync(wt); } catch { /* ignore */ }
  for (const n of ws.sort()) roots.push(path.join(wt, n));
  return roots;
}

function pngsIn(dir) {
  const out = [];
  let ents = [];
  try { ents = fs.readdirSync(dir, {withFileTypes: true}); } catch { return out; }
  for (const e of ents) if (e.isFile() && /\.png$/i.test(e.name)) { try { out.push({name: e.name, mtime: fs.statSync(path.join(dir, e.name)).mtimeMs}); } catch { /* ignore */ } }
  return out;
}

// returns [{kind, base, abs, ...}] over assets/previews of all roots (depth <= 3)
export function scanPreviews(roots) {
  const cands = [];
  const walk = (dir, root, depth) => {
    let ents = [];
    try { ents = fs.readdirSync(dir, {withFileTypes: true}); } catch { return; }
    for (const e of ents) {
      const p = path.join(dir, e.name);
      if (e.isFile() && /\.png$/i.test(e.name)) { let m = 0; try { m = fs.statSync(p).mtimeMs; } catch { /* ignore */ } cands.push({kind: 'file', base: lc(e.name.slice(0, -4)), abs: p, mtime: m, root}); }
      else if (e.isDirectory() && e.name !== 'workbench' && depth < 3) {
        cands.push({kind: 'dir', base: lc(e.name), abs: p, files: pngsIn(p), workbench: pngsIn(path.join(p, 'workbench')), root});
        walk(p, root, depth + 1);
      }
    }
  };
  for (const r of roots) walk(path.join(r, 'assets', 'previews'), r, 0);
  return cands;
}

// ---------------------------------------------------------------- in-game pictures (<out>/ingame)
// Another session drops <entry-id>.png|jpg|jpeg there, plus an optional quellen.json {"<entry-id>": "welt"|"studio"}.
// Exact id match only (case-sensitive); anything else is reported, never guessed.
export const INGAME_SOURCES = {welt: 'in der Welt', studio: 'Studio-Ansicht', unbekannt: 'Spielbild (Herkunft nicht angegeben)'};
const IMG_EXT = /\.(png|jpe?g)$/i;

// files: [{name, abs, mtime, size}]; ids: entry ids. Returns {picks: Map(id -> file), unmatched: [file names]}.
// Two files for one id (png + jpg): the newest wins.
export function matchIngame(files, ids) {
  const want = new Set(ids);
  const picks = new Map();
  const unmatched = [];
  for (const f of files) {
    if (!IMG_EXT.test(f.name)) continue; // ingame-liste.json, quellen.json, notes: not pictures
    const stem = f.name.replace(IMG_EXT, '');
    if (!want.has(stem)) { unmatched.push(f.name); continue; }
    const cur = picks.get(stem);
    if (!cur || f.mtime > cur.mtime) picks.set(stem, f);
  }
  return {picks, unmatched: unmatched.sort()};
}

// raw: parsed quellen.json (or anything). Returns 'welt' | 'studio' | 'unbekannt'
// An entry is either the string or an object {art: 'welt'|'studio'|'fehlt', quelle, hinweis}; 'fehlt' (no picture expected) and
// anything else count as unbekannt.
const ingameEntry = (raw, id) => raw && typeof raw === 'object' && Object.prototype.hasOwnProperty.call(raw, id) ? raw[id] : null;
export function ingameSource(raw, id) {
  const e = ingameEntry(raw, id);
  const v = e && typeof e === 'object' ? e.art : e;
  return v === 'welt' || v === 'studio' ? v : 'unbekannt';
}
// tooltip text "quelle - hinweis" from the object form, else ''
export function ingameNote(raw, id) {
  const e = ingameEntry(raw, id);
  if (!e || typeof e !== 'object') return '';
  return [e.quelle, e.hinweis].filter(x => typeof x === 'string' && x.trim()).join(' - ');
}

export function scanIngame(dir) {
  let ents = [];
  try { ents = fs.readdirSync(dir, {withFileTypes: true}); } catch { return {files: [], sources: {}}; }
  const files = [];
  for (const e of ents) {
    if (!e.isFile()) continue;
    try { const st = fs.statSync(path.join(dir, e.name)); files.push({name: e.name, abs: path.join(dir, e.name), mtime: st.mtimeMs, size: st.size}); } catch { /* ignore */ }
  }
  let sources = {};
  try { sources = JSON.parse(fs.readFileSync(path.join(dir, 'quellen.json'), 'utf8')); } catch { /* none or unreadable: all "unbekannt" */ }
  return {files, sources};
}

// cache key: path, mtime and size, so a retaken shot (new time or size) is resized again
export const ingameKey = f => sha1(`${f.abs}|${f.mtime}|${f.size}`).slice(0, 16);

// ---------------------------------------------------------------- Roblox fetch
const sleep = ms => new Promise(r => setTimeout(r, ms));
const sha1 = b => crypto.createHash('sha1').update(b).digest('hex');
const API = 'https://thumbnails.roblox.com/v1/assets';

async function fetchRetry(url, tries, validate) {
  let last = 'kein Versuch';
  for (let t = 0; t < tries; t++) {
    try {
      const r = await fetch(url, {headers: {'user-agent': 'asset-overview'}});
      const bytes = Buffer.from(await r.arrayBuffer());
      const v = validate(r, bytes);
      if (!v) return {ok: true, r, bytes};
      last = v;
      if (r.status === 429) await sleep(5000 * (t + 1));
    } catch (err) { last = String(err.message ?? err); }
    await sleep(1500 * (t + 1));
  }
  return {ok: false, reason: last};
}

// ids: array of asset id strings. cacheDir/raw/<id>.png holds accepted images. Returns {status: Map(id -> 'ok'|reason)}
export async function fetchThumbnails(ids, cacheDir, log = console.log) {
  const rawDir = path.join(cacheDir, 'raw');
  fs.mkdirSync(rawDir, {recursive: true});
  const status = new Map();
  let todo = ids.filter(id => { if (fs.existsSync(path.join(rawDir, id + '.png'))) { status.set(id, 'ok'); return false; } return true; });
  const delays = [0, 4000, 8000, 15000, 25000, 40000];
  const pendingNote = new Map();
  for (let round = 0; round < delays.length && todo.length; round++) {
    if (delays[round]) await sleep(delays[round]);
    const retry = [];
    for (let i = 0; i < todo.length; i += 100) {
      const batch = todo.slice(i, i + 100);
      const url = `${API}?assetIds=${batch.join(',')}&size=420x420&format=Png`;
      const res = await fetchRetry(url, 4, (r, b) => r.status === 200 && /json/i.test(r.headers.get('content-type') ?? '') ? null : `api http ${r.status}`);
      if (!res.ok) { for (const id of batch) { status.set(id, `API: ${res.reason}`); retry.push(id); } continue; }
      let data = [];
      try { data = JSON.parse(res.bytes.toString('utf8')).data ?? []; } catch { /* ignore */ }
      const seen = new Set();
      const jobs = [];
      for (const d of data) {
        const id = String(d.targetId); seen.add(id);
        if (d.state === 'Completed' && d.imageUrl) jobs.push({id, url: d.imageUrl});
        else if (d.state === 'Pending') { status.set(id, 'Pending'); retry.push(id); }
        else status.set(id, `state ${d.state}`);
      }
      for (const id of batch) if (!seen.has(id)) { status.set(id, 'nicht in der Antwort'); }
      for (let k = 0; k < jobs.length; k += 8) {
        await Promise.all(jobs.slice(k, k + 8).map(async j => {
          const dl = await fetchRetry(j.url, 4, (r, b) => rejectReason({state: 'Completed', status: r.status, contentType: r.headers.get('content-type'), bytes: b}));
          if (dl.ok) { fs.writeFileSync(path.join(rawDir, j.id + '.png'), dl.bytes); status.set(j.id, 'ok'); }
          else status.set(j.id, `Download: ${dl.reason}`);
        }));
      }
    }
    todo = retry;
    log(`Roblox-Vorschau Runde ${round + 1}: ${todo.length} noch offen`);
  }
  void pendingNote;
  // hash all cached raw images; identical hash across different asset ids = placeholder
  const hashes = new Map();
  for (const f of fs.readdirSync(rawDir)) if (/^\d+\.png$/.test(f)) hashes.set(f.slice(0, -4), sha1(fs.readFileSync(path.join(rawDir, f))));
  const {rejected, groups} = duplicateHashes(hashes);
  for (const id of rejected.keys()) {
    try { fs.unlinkSync(path.join(rawDir, id + '.png')); } catch { /* ignore */ }
    try { fs.unlinkSync(path.join(cacheDir, 'thumbs', id + '.jpg')); } catch { /* ignore */ }
    status.set(id, 'Platzhalter (gleicher Hash bei mehreren Ids)');
  }
  return {status, groups};
}

// ---------------------------------------------------------------- resize (Windows System.Drawing)
export function resizeAll(pairs, {max = 240, quality = 68} = {}) {
  const todo = pairs.filter(([src, dst]) => !fs.existsSync(dst) && fs.existsSync(src));
  if (!todo.length) return {done: 0, failed: 0};
  if (process.platform !== 'win32') return {done: 0, failed: todo.length, note: 'Verkleinern braucht Windows (System.Drawing)'};
  const tmp = path.join(os.tmpdir(), `resize-${process.pid}.tsv`);
  fs.writeFileSync(tmp, todo.map(([s, d]) => `${s}\t${d}`).join('\n'));
  const r = spawnSync('powershell.exe', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', path.join(HERE, 'resize-thumbs.ps1'), '-List', tmp, '-Max', String(max), '-Quality', String(quality)], {encoding: 'utf8', maxBuffer: 1 << 26});
  try { fs.unlinkSync(tmp); } catch { /* ignore */ }
  const failed = todo.filter(([, d]) => !fs.existsSync(d)).length;
  return {done: todo.length - failed, failed, note: failed ? (r.stderr || r.stdout || '').slice(0, 400) : undefined};
}

// ---------------------------------------------------------------- design pictures (crops of private design sheets)
// assets/catalog/catalog-pictures.json: {"<entry id>": {design: {file, sheetSize:[w,h], crop:[x0,y0,x1,y1], caption}}}.
// `file` is relative to <designRoot> (default %USERPROFILE%\Documents\EldoriaBackup); images are never committed.
// Crops are made by ONE headless Blender run (tools/crop-design.py) and cached; every failure is a reason, never a crash.
export const NO_DESIGN = 'kein Designbild (nicht zugeordnet)';
const isInt = v => Number.isInteger(v);

// returns null when the spec is usable, else a short reason
export function validateDesignSpec(d) {
  if (!d || typeof d !== 'object') return 'Eintrag ohne design';
  if (typeof d.file !== 'string' || !d.file) return 'file fehlt';
  if (path.isAbsolute(d.file) || /^[a-z]:/i.test(d.file) || d.file.split(/[\\/]/).includes('..')) return 'file muss relativ sein (kein absoluter Pfad, kein ..)';
  if (!Array.isArray(d.sheetSize) || d.sheetSize.length !== 2 || !d.sheetSize.every(v => isInt(v) && v > 0)) return 'sheetSize ungueltig';
  const [w, h] = d.sheetSize;
  if (!Array.isArray(d.crop) || d.crop.length !== 4 || !d.crop.every(isInt)) return 'crop ungueltig';
  const [x0, y0, x1, y1] = d.crop;
  if (!(x0 >= 0 && y0 >= 0 && x0 < x1 && y0 < y1 && x1 <= w && y1 <= h)) return 'crop ausserhalb des Blatts';
  return null;
}

export const designKey = (spec, stat) => sha1(`${spec.file}|${spec.sheetSize}|${spec.crop}|${stat.mtimeMs}|${stat.size}`).slice(0, 16);

function findBlender() {
  const cands = [[process.env.BLENDER, []], ['blender', []], ['mise', ['exec', '--', 'blender']]];
  if (process.platform === 'win32') {
    const base = path.join(process.env.ProgramFiles ?? 'C:\\Program Files', 'Blender Foundation');
    try { for (const d of fs.readdirSync(base).sort().reverse()) cands.push([path.join(base, d, 'blender.exe'), []]); } catch { /* none */ }
  }
  for (const [cmd, pre] of cands) {
    if (!cmd) continue;
    const r = spawnSync(cmd, [...pre, '--version'], {encoding: 'utf8'});
    if (r.status === 0) return [cmd, pre];
  }
  return null;
}

// default cropper: jobs [{id,src,dst,sheetSize,crop,max}] -> {id: {ok, reason?}}; one Blender process for all jobs
export function blenderCropper(jobs) {
  const fail = reason => Object.fromEntries(jobs.map(j => [j.id, {ok: false, reason}]));
  const b = findBlender();
  if (!b) return fail('Blender nicht gefunden');
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'crop-design-'));
  const jf = path.join(tmp, 'jobs.json'), rf = path.join(tmp, 'results.json');
  try {
    fs.writeFileSync(jf, JSON.stringify(jobs));
    const r = spawnSync(b[0], [...b[1], '-b', '--factory-startup', '--disable-autoexec', '-P', path.join(HERE, 'crop-design.py'), '--', jf, rf], {encoding: 'utf8', maxBuffer: 1 << 26, timeout: 120000});
    if (!fs.existsSync(rf)) return fail(`Blender-Lauf ohne Ergebnis (${r.status}): ${(r.stderr || r.stdout || '').slice(-200)}`);
    return JSON.parse(fs.readFileSync(rf, 'utf8'));
  } catch (err) { return fail(String(err.message ?? err)); }
  finally { try { fs.rmSync(tmp, {recursive: true, force: true}); } catch { /* ignore */ } }
}

// entries: katalog entries; opts: {catalogFile, designRoot, cacheDir, cropper?, log?}
// returns {map: Map(id -> {thumb, caption, key, reason}), unknown: [ids not in entries], made, cached}
export function buildDesign(entries, opts) {
  const log = opts.log ?? console.log;
  const map = new Map(), unknown = [];
  let raw = {};
  try { raw = JSON.parse(fs.readFileSync(opts.catalogFile, 'utf8')); } catch { return {map, unknown, made: 0, cached: 0}; }
  const known = new Set(entries.map(e => e.id));
  const dir = path.join(opts.cacheDir, 'design');
  fs.mkdirSync(dir, {recursive: true});
  const jobs = [];
  let cached = 0;
  for (const [id, v] of Object.entries(raw)) {
    if (!known.has(id)) { unknown.push(id); log(`Designbild fuer unbekannte Id (ignoriert): ${id}`); continue; }
    const spec = v?.design;
    const bad = validateDesignSpec(spec);
    if (bad) { map.set(id, {reason: `kein Designbild (${bad})`}); continue; }
    const src = path.join(opts.designRoot, ...spec.file.split(/[\\/]/));
    let st;
    try { st = fs.statSync(src); } catch { map.set(id, {reason: 'kein Designbild (Datei fehlt)'}); continue; }
    const key = designKey(spec, st), dst = path.join(dir, key + '.jpg');
    const rec = {thumb: dst, caption: spec.caption ?? '', key};
    map.set(id, rec);
    if (fs.existsSync(dst)) cached++;
    else if (!jobs.some(j => j.dst === dst)) jobs.push({id, src, dst, sheetSize: spec.sheetSize, crop: spec.crop, max: INGAME_MAX});
  }
  let made = 0;
  if (jobs.length) {
    const res = (opts.cropper ?? blenderCropper)(jobs) ?? {};
    for (const j of jobs) {
      const r = res[j.id];
      if (r?.ok && fs.existsSync(j.dst)) { made++; continue; }
      // all entries sharing this crop (same cache file) get the same reason
      for (const [id, rec] of map) if (rec.thumb === j.dst) map.set(id, {reason: `kein Designbild (${r?.reason ?? 'Zuschnitt fehlgeschlagen'})`});
    }
  }
  log(`Designbilder: ${map.size} Eintraege, neu zugeschnitten ${made}, aus Cache ${cached}, ohne Bild ${[...map.values()].filter(x => x.reason).length}`);
  return {map, unknown, made, cached};
}

// ---------------------------------------------------------------- build (used by asset-overview.mjs)
export const INGAME_MAX = 320, INGAME_QUALITY = 64;
const fmtDate = ms => new Date(ms).toISOString().slice(0, 10);

// entries: katalog.json eintraege; opts: {projects, cacheDir, network}
// returns {pics: Map(entry id -> {b:{file,date,workbench}|null, r:{id,labels,reason}}), b64: string[], stats}
export async function buildPictures(entries, opts) {
  const log = opts.log ?? console.log;
  const roots = renderRoots(opts.projects);
  const cands = scanPreviews(roots);
  log(`Render-Suche: ${roots.length} Ordner, ${cands.length} Kandidaten`);
  fs.mkdirSync(path.join(opts.cacheDir, 'blender'), {recursive: true});
  fs.mkdirSync(path.join(opts.cacheDir, 'thumbs'), {recursive: true});
  fs.mkdirSync(path.join(opts.cacheDir, 'ingame'), {recursive: true});
  const shared = sharedIds(entries);
  const picks = new Map();
  for (const e of entries) {
    let b = null;
    if (!EXCLUDE_BLENDER[e.id]) {
      const alias = BLENDER_ALIASES[e.id];
      let hit = null;
      if (alias) {
        for (const r of roots) { const p = path.join(r, 'assets', 'previews', alias); try { const m = fs.statSync(p).mtimeMs; if (!hit || m > hit.mtime) hit = {path: p, mtime: m, workbench: false, root: r}; } catch { /* ignore */ } }
      }
      hit = hit ?? pickBlender(e.id, cands);
      if (hit) b = {src: hit.path, mtime: hit.mtime, date: fmtDate(hit.mtime), workbench: hit.workbench, wt: path.basename(hit.root)};
    }
    const r = EXCLUDE_ROBLOX[e.id] ? {id: null, labels: [], reason: 'kein Bild (ausgeschlossen: ' + EXCLUDE_ROBLOX[e.id] + ')'} : pickRoblox(e, shared);
    picks.set(e.id, {b, r});
  }
  // in-game pictures
  const ig = scanIngame(opts.ingameDir ?? path.join(opts.cacheDir, '..', 'ingame'));
  const igm = matchIngame(ig.files, entries.map(e => e.id));
  for (const [id, f] of igm.picks) picks.get(id).g = {src: f.abs, key: ingameKey(f), quelle: ingameSource(ig.sources, id), note: ingameNote(ig.sources, id), date: fmtDate(f.mtime)};
  for (const n of igm.unmatched) log(`Spielbild ohne passenden Eintrag (ignoriert): ${n}`);
  log(`Spielbilder zugeordnet: ${igm.picks.size}, ohne Eintrag: ${igm.unmatched.length}`);
  const blenderMatched = [...picks.values()].filter(p => p.b).length;
  log(`Blender-Renders zugeordnet: ${blenderMatched} von ${entries.length}${blenderMatched < 400 ? '  <-- AUFFAELLIG WENIG, Suchordner pruefen' : ''}`);

  // Roblox thumbnails
  const wantIds = [...new Set([...picks.values()].map(p => p.r.id).filter(Boolean))];
  let status = new Map(), groups = [];
  if (opts.network !== false) ({status, groups} = await fetchThumbnails(wantIds, opts.cacheDir, log));
  else for (const id of wantIds) status.set(id, fs.existsSync(path.join(opts.cacheDir, 'raw', id + '.png')) ? 'ok' : 'nicht geladen (--no-network)');

  // resize
  const pairs = [];
  for (const p of picks.values()) {
    if (p.b) { p.b.key = sha1(`${p.b.src}|${p.b.mtime}`).slice(0, 16); p.b.thumb = path.join(opts.cacheDir, 'blender', p.b.key + '.jpg'); pairs.push([p.b.src, p.b.thumb]); }
    if (p.r.id && status.get(p.r.id) === 'ok') pairs.push([path.join(opts.cacheDir, 'raw', p.r.id + '.png'), path.join(opts.cacheDir, 'thumbs', p.r.id + '.jpg')]);
  }
  const rz = resizeAll(pairs);
  const gpairs = [];
  for (const p of picks.values()) if (p.g) { p.g.thumb = path.join(opts.cacheDir, 'ingame', p.g.key + '.jpg'); gpairs.push([p.g.src, p.g.thumb]); }
  const rg = resizeAll(gpairs, {max: INGAME_MAX, quality: INGAME_QUALITY});
  log(`Spielbilder verkleinert: ${rg.done}, fehlgeschlagen: ${rg.failed}${rg.note ? ' (' + rg.note + ')' : ''}`);
  log(`Verkleinert: ${rz.done}, fehlgeschlagen: ${rz.failed}${rz.note ? ' (' + rz.note + ')' : ''}`);

  // embed (deduplicated by content)
  const b64 = [], index = new Map();
  const embed = f => {
    if (!f || !fs.existsSync(f)) return -1;
    const data = fs.readFileSync(f); const h = sha1(data);
    if (!index.has(h)) { index.set(h, b64.length); b64.push(data.toString('base64')); }
    return index.get(h);
  };
  const reasons = {};
  const design = opts.designCatalog ? buildDesign(entries, {catalogFile: opts.designCatalog, designRoot: opts.designRoot, cacheDir: opts.cacheDir, cropper: opts.cropper, log}) : {map: new Map(), unknown: []};
  for (const [id, p] of picks) {
    const d = design.map.get(id);
    p.di = d?.thumb ? embed(d.thumb) : -1;
    p.d = d ? {caption: d.caption ?? '', reason: p.di < 0 ? (d.reason ?? 'kein Designbild (Zuschnitt fehlt)') : null} : null;
    p.gi = p.g ? embed(p.g.thumb) : -1;
    if (p.gi < 0) p.g = null;
    p.bi = p.b ? embed(p.b.thumb) : -1;
    if (p.bi < 0) p.b = null;
    p.ri = -1;
    if (p.r.id) {
      const st = status.get(p.r.id);
      if (st === 'ok') p.ri = embed(path.join(opts.cacheDir, 'thumbs', p.r.id + '.jpg'));
      if (p.ri < 0) { p.r = {id: p.r.id, labels: [], reason: `kein Bild (Roblox liefert keins: ${st === 'ok' ? 'Verkleinern fehlgeschlagen' : st})`}; }
    }
    if (p.ri < 0) { reasons[p.r.reason] = (reasons[p.r.reason] ?? 0) + 1; }
  }
  return {picks, b64, stats: {design: {with: [...picks.values()].filter(x => x.di >= 0).length, unknown: design.unknown}, ingame: igm.picks.size, ingameUnmatched: igm.unmatched, blenderMatched, roots: roots.length, candidates: cands.length, noImageReasons: reasons, placeholderGroups: groups, wantIds: wantIds.length, resize: rz}};
}
