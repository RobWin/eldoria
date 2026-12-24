// Seed step of tools/model-catalog.mjs: creates missing sidecars once. Never overwrites an existing file.
// Reads Roblox ids from the assets/catalog tables and planned weapons from docs/WEAPON-ARSENAL.md.
// This is the only place that parses markdown; `generate` does not.
import fs from 'node:fs';
import path from 'node:path';

const prefixed = (prefix, names) => Object.fromEntries(names.split(' ').map(n => [n, prefix + n]));
// Explicit name maps: catalog table name -> sidecar id. A name that is not here is reported, never guessed.
// Landscape and vegetation tables are mapped separately: "dead-tree-a" exists in both kits.
export const NAME_MAP = {
  ...prefixed('env-greenvale-', 'sunken-abbey willowmill kingsbridge rock-d rock-e rock-f rock-g stump log wall-ruin fence-wood fence-rail fence-broken fern'),
  ...Object.fromEntries('wall-straight wall-breach corner-tower corner-tower-b keep gatehouse rampart-stair distant'.split(' ').map(n => [`crownkeep ${n}`, `env-greenvale-crownkeep-${n}`])),
  ...prefixed('env-ashlands-', 'ash-boulder banner-post basalt-columns bone-spike-fence dead-tree-a dead-tree-b hide-tent lava-crust-rock obsidian-shards obsidian-spire war-drum war-gate'),
  'fence (flat colours)': 'env-greenvale-fence-wood', // docs/GREENVALE-STUDIO-IMPORT-TEST.md
  'Willowmill (textured)': 'env-greenvale-willowmill',
  'longsword v3 (untextured)': 'eldoria-weapon-longsword-v3',
  'longsword v3 textured': 'eldoria-weapon-longsword-v3',
  'longsword v3 vertex-coloured (Model)': 'eldoria-weapon-longsword-v3',
  'longsword v1 (Model)': 'eldoria-weapon-longsword-v1',
  'longsword v3 colour map (Image)': 'eldoria-weapon-longsword-v3',
  'longsword v3 normal map (Image)': 'eldoria-weapon-longsword-v3',
  'longsword v3 roughness map (Image)': 'eldoria-weapon-longsword-v3',
  'longsword v3 metalness map (Image)': 'eldoria-weapon-longsword-v3',
  'env-greenvale-house-walkable (visual, 6 modules)': 'env-greenvale-house-walkable',
  'env-greenvale-house-walkable-collision (77 parts)': 'env-greenvale-house-walkable',
};
// Vegetation names are env-veg-<name> or <name>, with an optional -v2 revision suffix.
const VEG = ('alpine-cushion alpine-willow-a alpine-willow-b ash-fern ash-grass-a ash-grass-b ash-grass-c ash-scrub-a ash-scrub-b berry-bush-a berry-bush-b berry-bush-c birch-a birch-b blossom-tree bluebell bone-thorns bramble-a bramble-b bramble-c buttercup cattails charred-roots charred-tree-a charred-tree-b cinder-litter clover-patch daisy dead-tree-a dead-tree-b edelweiss ember-bloom ember-crust ember-crystal ember-reeds ember-thorn-a ember-thorn-b ember-thorn-c fern-a fern-b fern-c fire-cap-a fire-cap-b fire-poppy foxglove frost-birch frost-fern frost-heather-a frost-heather-b fruit-tree gentian giant-lumen-tree giant-mushroom-a giant-mushroom-b giant-mushroom-stone glow-fern glow-moss grass-tuft-a grass-tuft-b grass-tuft-c hazel-a hazel-b hazel-c heart-tree heather-a heather-b heather-c holly-a holly-b holly-c ice-crystal-a ice-crystal-b ivy-a ivy-b lavender leaf-litter-a leaf-litter-b lichen-patch lily-pads lumen-blossom-tree lumen-hazel maple-autumn-a maple-autumn-b moon-lily-pads moon-willow moonbell moonstone-crystal moss-patch mountain-pine-a mountain-pine-a-snow mountain-pine-b mountain-pine-b-snow mushroom-brown mushroom-cluster mushroom-glow mushroom-red oak-a oak-ancient oak-b oak-c petal-litter pine-litter poppy reeds root-patch sapling-birch sapling-oak sapling-pine sapling-silver sapling-spruce scorched-oak silver-grass-a silver-grass-b silver-reeds silver-roots silverleaf-tree-a silverleaf-tree-b snow-grass-a snow-grass-b snow-pile-a snow-pile-b spirit-lily spore-cap-a spore-cap-b spruce-large spruce-large-snow spruce-small spruce-small-snow starberry-bush-a starberry-bush-b starflower starlight-vine-a starlight-vine-b stone-cap sunflower tall-grass thorn-tree wildmix-a wildmix-b willow').split(' ');
export const VEG_NAME_MAP = Object.fromEntries(VEG.flatMap(n => [n, `env-veg-${n}`, `${n}-v2`].map(alias => [alias, `env-veg-${n}`])));

const RACES = {H: 'human', E: 'elf', D: 'dwarf', O: 'orc'};
const PEOPLE = {...RACES, G: 'goblin', B: 'bandit', U: 'undead', T: 'ogre', L: 'legendary'};

// Ids without a spec on this branch: [category, tags, summary, realms, extra sidecar keys].
const SPEC_MISSING = {
  'eldoria-weapon-dagger-goblin-v1': ['weapon', ['goblin', 'dagger'], 'Goblin dagger', [], {arsenalId: 'G05'}],
  'eldoria-weapon-dagger-bandit-v1': ['weapon', ['bandit', 'dagger'], 'Bandit dagger', [], {arsenalId: 'B11'}],
  'eldoria-weapon-hammer-goblin-clubhammer-v1': ['weapon', ['goblin', 'hammer'], 'Goblin clubhammer', [], {arsenalId: 'G09'}],
  'eldoria-weapon-hammer-bandit-mace-v1': ['weapon', ['bandit', 'hammer'], 'Bandit mace', [], {arsenalId: 'B08'}],
  'eldoria-weapon-hammer-undead-gravemaul-v1': ['weapon', ['undead', 'hammer'], 'Undead gravemaul', [], {arsenalId: 'U07'}],
  'eldoria-weapon-spear-bandit-v1': ['weapon', ['bandit', 'spear'], 'Bandit spear', [], {arsenalId: 'B10'}],
  'eldoria-weapon-spear-goblin-v1': ['weapon', ['goblin', 'spear'], 'Goblin spear', [], {arsenalId: 'G10'}],
  'env-greenvale-house-walkable': ['structure', ['house', 'walkable'], 'Walkable Greenvale house prototype (6 visual modules, separate collision model)', ['human']],
};

// Weapons with a spec only on an unmerged local branch: [id part, arsenal row, type, name, branch].
const UNMERGED = [
  ['dagger-bandit-boot', 'B05', 'dagger', 'Bandit boot knife', 'claude/model-dagger-8f252a'],
  ['dagger-bandit-short', 'B12', 'dagger', 'Bandit short working knife', 'claude/model-dagger-8f252a'],
  ['dagger-bandit-stiletto', 'B04', 'dagger', 'Bandit stiletto', 'claude/model-dagger-8f252a'],
  ['dagger-dwarf-chisel', 'D07', 'dagger', 'Dwarf chisel dagger', 'claude/model-dagger-8f252a'],
  ['dagger-dwarf-mining', 'D06', 'dagger', 'Dwarf mining knife', 'claude/model-dagger-8f252a'],
  ['dagger-dwarf', 'D05', 'dagger', 'Dwarf rune dagger', 'claude/model-dagger-8f252a'],
  ['dagger-elf-stiletto', 'E07', 'dagger', 'Elf silk stiletto', 'claude/model-dagger-8f252a'],
  ['dagger-elf-thorn', 'E06', 'dagger', 'Elf thorn knife', 'claude/model-dagger-8f252a'],
  ['dagger-elf', 'E05', 'dagger', 'Elf leaf dagger', 'claude/model-dagger-8f252a'],
  ['dagger-goblin-hook', 'G04', 'dagger', 'Goblin hook knife', 'claude/model-dagger-8f252a'],
  ['dagger-goblin-shiv', 'G03', 'dagger', 'Goblin rusty shiv', 'claude/model-dagger-8f252a'],
  ['dagger-human-short', 'H17', 'dagger', 'Human short baselard dagger', 'claude/model-dagger-8f252a'],
  ['dagger-human-throwing', 'H07', 'dagger', 'Human throwing knife', 'claude/model-dagger-8f252a'],
  ['dagger-human', 'H16', 'dagger', 'Human baselard dagger', 'claude/model-dagger-8f252a'],
  ['dagger-orc-bone', 'O05', 'dagger', 'Orc bone knife', 'claude/model-dagger-8f252a'],
  ['dagger-orc', 'O06', 'dagger', 'Orc jagged dirk', 'claude/model-dagger-8f252a'],
  ['dagger-tusk', 'O07', 'dagger', 'Tusk dagger', 'claude/model-dagger-8f252a'],
  ['dagger-undead', 'U04', 'dagger', 'Undead grave dagger', 'claude/model-dagger-8f252a'],
  ['hammer-dwarf-greathammer', 'D11', 'hammer', 'Dwarf greathammer', 'claude/model-hammer-a63811'],
  ['hammer-elf-oakmace', 'E11', 'hammer', 'Elf oak mace', 'claude/model-hammer-a63811'],
  ['hammer-human-flangedmace', 'H11', 'hammer', 'Human flanged mace', 'claude/model-hammer-a63811'],
  ['hammer-human-warhammer', 'H12', 'hammer', 'Human warhammer', 'claude/model-hammer-a63811'],
  ['hammer-orc-maul', 'O12', 'hammer', 'Orc maul', 'claude/model-hammer-a63811'],
  ['spear-halberd', 'D13', 'spear', 'Dwarf halberd', 'claude/model-spear-68757f'],
  ['spear-elf', 'E13', 'spear', 'Elven spear', 'claude/model-spear-68757f'],
  ['spear-human', 'H13', 'spear', 'Human spear', 'claude/model-spear-68757f'],
  ['spear-orc', 'O13', 'spear', 'Orc barbed spear', 'claude/model-spear-68757f'],
  ['spear-wraith', 'U09', 'spear', 'Wraith spear', 'claude/model-spear-68757f'],
  ['staff-dwarf-runic', 'D15', 'staff', 'Dwarven runic staff', 'claude/model-staff-dwarf'],
];
for (const [part, row, type, name, branch] of UNMERGED) {
  SPEC_MISSING[`eldoria-weapon-${part}-v1`] = ['weapon', [type, PEOPLE[row[0]]], name,
    RACES[row[0]] ? [RACES[row[0]]] : [], {arsenalId: row, unmergedBranch: branch}];
}

// Arsenal rows built as a spec that carries no arsenalId.
export const BUILT_WITHOUT_ARSENAL_ID = {H01: 'eldoria-weapon-longsword-v3', O08: 'eldoria-weapon-cleaver-v3'};

const ids = (prefix, list) => list.split(' ').map(n => prefix + n);
const CATEGORY_OF = {};
const assign = (category, list) => { for (const id of list) CATEGORY_OF[id] = category; };
// Surprise kit: every id is listed; a new piece throws until it is added here.
const surprise = (realm, list) => ids(`env-surprise-${realm}-`, list);
assign('rock', [...surprise('dwa', 'collapsed-rubble ore-outcrop'), ...surprise('orc', 'obsidian-ring')]);
assign('vegetation', surprise('elf', 'fairy-ring'));
assign('structure', [
  ...surprise('dwa', 'chain-lift chasm-bridge chasm-bridge-broken cliff-facade cliff-hut forge-furnace forge-ruin gate-portal gate-recess hall-column hall-corner hall-wall ice-cave-mouth king-statue mine-shaft-entrance rock-stair switchback-landing terrace-ledge vault-door'),
  ...surprise('elf', 'canopy-platform crystal-vault-door glow-cave-mouth hollow-tree-door moon-shrine root-portal rope-bridge ruined-moon-arch'),
  ...surprise('hum', 'bandit-tent bandit-watch cellar-hatch crypt-entrance far-chapel-hill far-village hermit-hut inn-house old-well ruin-chapel rune-dais shipwreck smithy-house standing-stones wayshrine'),
  ...surprise('orc', 'ash-cave-mouth iron-gate raider-tent scaffold-lift spiked-tower'),
]);
assign('structure', surprise('dwa', 'frozen-wreck'));
assign('prop', [
  ...surprise('dwa', 'barrel bunk great-throne hall-table kitchen-hearth mine-cart ore-crates rune-chest rune-stone tool-locker vault-hoard vent-face weapon-rack'),
  ...surprise('elf', 'carved-chest leaf-shelf root-table spirit-totem talan-bed'),
  ...surprise('hum', 'barrel captain-desk cottage-bed cottage-hearth cottage-shelf cottage-table crate-stack giant-ribcage hermit-cauldron inn-bar ornate-chest prisoner-cage reliquary sarcophagus smithy-anvil tavern-table wardrobe'),
  ...surprise('orc', 'armoury-rack barrel bone-pit burnt-wagon catapult fire-altar forge-pit giant-skull gibbet-cage loot-chest prison-cage siege-ram skull-totem war-brazier war-table'),
]);
const SURPRISE_REALMS = {dwa: 'dwarf', elf: 'elf', hum: 'human', orc: 'orc'};
const surpriseRealms = id => {
  const realm = SURPRISE_REALMS[/^env-surprise-([a-z]+)-/.exec(id)?.[1]];
  return realm ? [realm] : [];
};

const env = list => list.split(' ').map(n => `ENV-${n}`);
assign('terrain', [...env('001 002 003 004 022 401 208'), 'env-ashlands-lava-bank', 'env-ashlands-volcano-rim']);
assign('vegetation', env('005 016 025 033 101 102 107 206 201 210 308 410'));
assign('rock', env('015 402'));
assign('structure', env('006 007 008 009 010 011 012 013 017 018 019 020 021 023 024 105 106 108 110 202 203 204 205 209 301 302 307 309 403 404 405 408 409'));
assign('prop', env('014 026 027 028 029 030 031 032 034 035 103 104 109 207 303 304 305 306 310 406 407'));
assign('weapon', ids('GEAR-', '001 002 003 004 005 006 007 008'));
assign('prop', ids('ITEM-', '001 002 003'));
assign('rock', [...ids('env-greenvale-rock-', 'a b c d e f g'), ...ids('env-ashlands-', 'ash-boulder basalt-columns lava-crust-rock obsidian-shards obsidian-spire'), ...ids('env-veg-', 'ember-crystal ice-crystal-a ice-crystal-b moonstone-crystal snow-pile-a snow-pile-b')]);
assign('vegetation', [...ids('env-greenvale-', 'bush fern log oak-a oak-b stump'), ...ids('env-ashlands-', 'dead-tree-a dead-tree-b')]);
assign('structure', [...ids('env-ashlands-', 'bone-spike-fence hide-tent war-gate'), ...ids('env-greenvale-', 'fence-broken fence-rail fence-wood kingsbridge sunken-abbey wall-ruin willowmill')]);
assign('prop', ids('env-ashlands-', 'banner-post war-drum'));

function categoryOf(id, spec) {
  if (CATEGORY_OF[id]) return CATEGORY_OF[id];
  if (id.startsWith('env-veg-')) return 'vegetation';
  if (id.startsWith('env-greenvale-crownkeep-')) return 'structure';
  if (id.startsWith('eldoria-accessory-')) return 'accessory';
  if (/^eldoria-weapon-(arrow|bolt)-/.test(id)) return 'ammunition';
  if (id.startsWith('eldoria-weapon-')) return 'weapon';
  if (spec.tags.includes('r15-body')) return 'character-body';
  if (id.startsWith('characters-')) return 'character-kit';
  if (id.startsWith('creatures-')) return 'creature';
  throw new Error(`seed: no category for ${id}`);
}

function tables(text) {
  const rows = [];
  let section = '';
  for (const line of text.replace(/\r/g, '').split('\n')) {
    if (line.startsWith('## ')) section = line.slice(3).trim();
    else if (line.startsWith('|') && !/^\|[-| :]+\|$/.test(line)) rows.push({section, cells: line.slice(1, -1).split('|').map(c => c.trim())});
  }
  return rows;
}
const digits = cell => /^`?(?:rbxassetid:\/\/)?(\d{6,})`?$/.exec(cell ?? '')?.[1];

// Sections whose ids are shared textures or third-party packs and belong to no single model.
const ID_TABLES = ['roblox-asset-ids.md', 'roblox-landscape-asset-ids.md', 'roblox-vegetation-asset-ids.md', 'roblox-model-ids-provenance.md', 'roblox-surprise-asset-ids.md'];
const SHARED_SECTIONS = /^(Greenvale exterior trim sheet|Third-party test packs|Bark texture sets)/;

export function collectIds(catalogDir, specs) {
  const byModel = {}, unmatched = [], placed = {}, notes = {};
  const add = (model, entry) => {
    const list = byModel[model] ??= [];
    const old = list.find(i => i.id === entry.id);
    if (!old) list.push(entry);
    else if (entry.state === 'superseded') old.state = 'superseded';
  };
  const read = file => tables(fs.readFileSync(path.join(catalogDir, file), 'utf8'));
  const pieceOwner = {};
  for (const [id, spec] of Object.entries(specs)) for (const p of spec.pieces ?? []) if (spec.tags && id.startsWith('characters-')) pieceOwner[spec.tags.includes('r15-body') ? `BodyMeshes/${spec.realms[0]?.replace(/^./, c => c.toUpperCase())}/${p.name}` : p.name] = id;

  // 1. character kits
  for (const {cells} of read('roblox-asset-ids.md')) {
    const [studioPath, mesh] = cells;
    if (!digits(mesh)) continue;
    const body = studioPath.startsWith('BodyMeshes/');
    const name = body ? studioPath.split('/').pop() : studioPath.split('/')[1];
    const model = pieceOwner[body ? studioPath : name];
    if (!model) { unmatched.push(`${studioPath} (roblox-asset-ids.md)`); continue; }
    add(model, {type: 'Mesh', id: digits(mesh), state: 'current', name});
    if (digits(cells[3])) add(model, {type: 'Mesh', id: digits(cells[3]), state: 'superseded', name});
  }

  // 2. main's tables
  const main = {};
  const model = (name, file, map = NAME_MAP) => {
    const found = Object.hasOwn(map, name) ? map[name] : null;
    if (!found) unmatched.push(`${name} (${file})`);
    return found;
  };
  for (const {section, cells} of read('roblox-landscape-asset-ids.md')) {
    if (SHARED_SECTIONS.test(section)) continue;
    if (section === 'Enemy weapon meshes') {
      const [, modelId, meshId, source] = cells;
      if (!digits(modelId)) continue;
      const target = source.replace(/`/g, '');
      if (!specs[target] && !SPEC_MISSING[target]) { unmatched.push(`${target} (enemy weapons)`); continue; }
      add(target, {type: 'Model', id: digits(modelId), state: 'current'});
      add(target, {type: 'Mesh', id: digits(meshId), state: 'current'});
      continue;
    }
    if (section.startsWith('Walkable house') && cells[1] === 'Image') continue;
    const idCell = cells.slice(1).find(digits);
    if (!idCell) continue;
    const name = cells[0], target = model(name, 'roblox-landscape-asset-ids.md');
    if (!target) continue;
    const type = name.endsWith('(Image)') ? 'Image' : 'Model';
    const state = name === 'longsword v1 (Model)' ? 'superseded' : 'current';
    const suffix = name.startsWith('env-greenvale-house-walkable') ? {name: name.includes('collision') ? 'collision' : 'visual'} : {};
    add(target, {type, id: digits(idCell), state, ...suffix});
    main[target] = true;
    const mesh = /rbxassetid:\/\/(\d+)/.exec(cells[2] ?? '')?.[1];
    if (mesh) add(target, {type: 'Mesh', id: mesh, state});
    if (suffix.name) placed[target] = {place: 'Eldoria (draft test place), Workspace/_Landscape/Dressing/HouseTest', date: '2026-12-21', evidence: 'assets/catalog/roblox-landscape-asset-ids.md, walkable house Studio notes; not walk-tested'};
  }
  for (const {section, cells} of read('roblox-vegetation-asset-ids.md')) {
    if (SHARED_SECTIONS.test(section) || !digits(cells[1])) continue;
    const target = specs[cells[0]] ? cells[0] : model(cells[0], 'roblox-vegetation-asset-ids.md', VEG_NAME_MAP);
    if (!target) continue;
    add(target, {type: 'Model', id: digits(cells[1]), state: 'current'});
    main[target] = true;
    if (cells.includes('in use')) placed[target] = {place: 'Eldoria (test place)', date: '2026-12-22', evidence: "assets/catalog/roblox-vegetation-asset-ids.md: status 'in use' (placed by the realm sessions); not re-checked"};
  }

  // Surprise kit: the table names are the spec ids. In-place revisions keep their id.
  if (fs.existsSync(path.join(catalogDir, 'roblox-surprise-asset-ids.md'))) {
    for (const {cells} of read('roblox-surprise-asset-ids.md')) {
      const [name] = cells, id = digits(cells[1]);
      if (!id) continue;
      if (!specs[name]) { unmatched.push(`${name} (roblox-surprise-asset-ids.md)`); continue; }
      add(name, {type: 'Model', id, state: 'current'});
    }
  }
  for (const file of fs.readdirSync(catalogDir).filter(f => f.endsWith('.md') && !ID_TABLES.includes(f)).sort()) {
    if (read(file).some(r => r.cells.some(digits))) unmatched.push(`${file} (id table not read by seed)`);
  }

  // 3. unmerged sources. main wins, except the PR 110 v3 rebuilds, which replace main's older uploads.
  const rows = read('roblox-model-ids-provenance.md').filter(r => digits(r.cells[1]));
  const revised = new Set(rows.filter(r => r.cells[0].endsWith('-v2')).map(r => r.cells[0].slice(0, -3)));
  for (const {section, cells} of rows) {
    const [name] = cells, id = digits(cells[1]);
    const target = model(name, 'roblox-model-ids-provenance.md', section.startsWith('PR 115') ? VEG_NAME_MAP : NAME_MAP);
    if (!target) continue;
    if (section.startsWith('PR 110')) {
      for (const i of byModel[target] ?? []) if (i.id !== id && i.type === 'Model') i.state = 'superseded';
      add(target, {type: 'Model', id, state: 'current'});
      placed[target] = {place: 'Eldoria (draft test place), Workspace/_Landscape', date: '2026-12-21', evidence: 'PR 110 catalog text (assets/catalog/roblox-model-ids-provenance.md); not walk-tested'};
      continue;
    }
    const known = byModel[target]?.some(i => i.id === id);
    const state = known ? 'current' : main[target] || revised.has(name) ? 'superseded' : 'current';
    add(target, {type: 'Model', id, state});
    if (state === 'current' && /batch [12]\b/i.test(section)) placed[target] ??= {place: 'Eldoria (draft test place)', date: '2026-12-22', evidence: 'PR 115 catalog text: batches 1 and 2 inserted (assets/catalog/roblox-model-ids-provenance.md)'};
  }
  for (const id of ['env-greenvale-crownkeep-wall-breach', 'env-greenvale-crownkeep-distant']) notes[id] = 'PR 110 calls this upload stale (older version than the repo source).';
  notes['eldoria-weapon-longsword-v3'] = 'Model 70744798453707 duplicates 124338075600887; its mesh id is the one used by CodeWeaponMeshes.';
  return {byModel, unmatched, placed, notes};
}

// Planned weapons: arsenal rows in state "new" or "hammer session" that nothing built covers.
export function plannedWeapons(markdown, builtArsenalIds) {
  const out = [];
  for (const line of markdown.replace(/\r/g, '').split('\n')) {
    const c = line.startsWith('|') ? line.slice(1, -1).split('|').map(x => x.trim()) : [];
    const [row, name, type, notes, , , state] = c;
    if (!/^[HEDOGBUTL]\d\d$/.test(row ?? '') || !['new', 'hammer session'].includes(state) || builtArsenalIds.has(row)) continue;
    out.push({row, name, type, notes: state === 'new' ? notes : `${notes} (claimed by hammer session; no spec on any local ref)`});
  }
  return out;
}

const TYPES = {S: 'sword', D: 'dagger', A: 'axe', H: 'hammer', P: 'spear', B: 'ranged', T: 'staff'};

export function seed(root, specs) {
  const catalogDir = path.join(root, 'assets', 'catalog'), dir = path.join(catalogDir, 'models');
  fs.mkdirSync(dir, {recursive: true});
  const {byModel, unmatched, placed, notes} = collectIds(catalogDir, specs);
  const created = [];
  const write = sidecar => {
    const file = path.join(dir, `${sidecar.id}.json`);
    if (fs.existsSync(file)) return;
    fs.writeFileSync(file, JSON.stringify(sidecar, null, 2) + '\n', {flag: 'wx'});
    created.push(sidecar.id);
  };
  const backlogFile = path.join(catalogDir, 'models-backlog.json');
  const backlog = fs.existsSync(backlogFile) ? JSON.parse(fs.readFileSync(backlogFile, 'utf8')) : [];
  const extras = id => ({
    ...(placed[id] ? {placed: placed[id]} : {}),
    ...(id === 'eldoria-weapon-longsword-v3' ? {importCorrection: {scale: 1 / 28, verified: false}} : {}),
    ...(id === 'eldoria-weapon-longsword-v1' ? {supersededBy: 'eldoria-weapon-longsword-v3'} : {}),
    ...(notes[id] ? {notes: notes[id]} : {}),
  });
  for (const id of Object.keys(specs)) {
    // categoryOf throws on unknown ids, so it is asked only when the sidecar is missing.
    if (!backlog.includes(id) && !fs.existsSync(path.join(dir, `${id}.json`))) write({id, summary: null, category: categoryOf(id, specs[id]), realms: surpriseRealms(id), tags: [], ids: byModel[id] ?? [], ...extras(id)});
  }
  for (const [id, [category, tags, summary, realms = [], extra = {}]] of Object.entries(SPEC_MISSING)) {
    if (!specs[id]) write({id, summary, category, realms, tags, ids: byModel[id] ?? [], specMissing: true, ...extra, ...extras(id)});
  }
  for (const id of Object.keys(byModel)) if (!specs[id] && !SPEC_MISSING[id]) unmatched.push(`${id} (mapped, but no spec and not listed as specMissing)`);
  const built = new Set([...Object.keys(BUILT_WITHOUT_ARSENAL_ID), ...Object.values(SPEC_MISSING).map(v => v[4]?.arsenalId)]);
  for (const file of fs.readdirSync(path.join(root, 'assets', 'specs'))) {
    if (file.startsWith('eldoria-weapon-')) built.add(JSON.parse(fs.readFileSync(path.join(root, 'assets', 'specs', file), 'utf8')).arsenalId);
  }
  const arsenal = fs.readFileSync(path.join(root, 'docs', 'WEAPON-ARSENAL.md'), 'utf8');
  for (const {row, name, type, notes: look} of plannedWeapons(arsenal, built)) {
    const people = PEOPLE[row[0]];
    write({id: `planned-weapon-${row.toLowerCase()}`, summary: `${name}: ${look}`, category: 'weapon', realms: RACES[row[0]] ? [RACES[row[0]]] : [],
      tags: [TYPES[type], people], ids: [], planned: {source: 'docs/WEAPON-ARSENAL.md', arsenalId: row}});
  }
  if (!fs.existsSync(backlogFile)) fs.writeFileSync(backlogFile, '[]\n');
  return {created, unmatched};
}
