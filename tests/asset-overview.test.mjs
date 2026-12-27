import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import {CATS, categoryOf, claudeBlendDirs} from '../tools/asset-overview.mjs';

const e = (id, catalogCategory = null, extra = {}) => ({id, catalogCategory, ...extra});

test('Waffen is a category and weapon/ammunition sidecars land in it', () => {
  assert.ok(CATS.includes('Waffen'));
  assert.equal(categoryOf(e('eldoria-weapon-bolt-crossbow-v1', 'weapon')), 'Waffen');
  assert.equal(categoryOf(e('eldoria-ammunition-arrow-v1', 'ammunition')), 'Waffen');
  assert.equal(categoryOf(e('planned-weapon-b01', 'weapon')), 'Waffen');
});

test('quivers go to Waffen, other accessories stay Requisiten', () => {
  assert.equal(categoryOf(e('eldoria-accessory-quiver-orc-full-v1', 'accessory')), 'Waffen');
  assert.equal(categoryOf(e('eldoria-accessory-belt-pouch-v1', 'accessory')), 'Requisiten');
});

test('BowOrcHorn and CrossbowDwarfHeavy are mapped explicitly, shields are not caught', () => {
  assert.equal(categoryOf(e('BowOrcHorn')), 'Waffen');
  assert.equal(categoryOf(e('CrossbowDwarfHeavy')), 'Waffen');
  assert.notEqual(categoryOf(e('env-markkit-warden-shield-a')), 'Waffen');
  assert.notEqual(categoryOf(e('env-markkit-warden-shield-a', 'prop')), 'Waffen');
});

test('non-model entries stay Effekte/Texturen even with a weapon name', () => {
  assert.equal(categoryOf(e('BowOrcHorn', null, {nonModel: true})), 'Effekte/Texturen');
});

test('claudeBlendDirs lists assets/source of each worktree, empty for a missing base', () => {
  assert.deepEqual(claudeBlendDirs(path.join(os.tmpdir(), 'does-not-exist-eldoria')), []);
  const base = fs.mkdtempSync(path.join(os.tmpdir(), 'eld-wt-'));
  try {
    fs.mkdirSync(path.join(base, 'b'));
    fs.mkdirSync(path.join(base, 'a'));
    const r = claudeBlendDirs(base);
    assert.deepEqual(r.map(x => x.wt), ['eldoria/.claude/worktrees/a', 'eldoria/.claude/worktrees/b']);
    assert.equal(r[0].dir, path.join(base, 'a', 'assets', 'source'));
  } finally { fs.rmSync(base, {recursive: true, force: true}); }
});

import {BLEND_ALIASES, MERGE_ENTRIES, scanCodeIds} from '../tools/asset-overview.mjs';
import {buildCatalog} from '../tools/model-catalog.mjs';
import {BLENDER_ALIASES} from '../tools/asset-pictures.mjs';

test('hand-written aliases point at real catalogue entries', () => {
  const ids = new Set(buildCatalog().map(c => c.id));
  for (const k of [...Object.keys(BLEND_ALIASES), ...Object.values(MERGE_ENTRIES), ...Object.keys(BLENDER_ALIASES)]) assert.ok(ids.has(k), k);
  for (const k of Object.keys(BLENDER_ALIASES)) assert.ok(k in BLEND_ALIASES, `${k}: picture alias without file alias`);
});

test('shields are not weapon aliases', () => {
  assert.ok(![...Object.keys(BLEND_ALIASES)].some(k => /shield/.test(k)));
});

test('scanCodeIds finds asset ids in code files, ignores short numbers and other files', () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'eld-src-'));
  try {
    fs.mkdirSync(path.join(d, 'sub'));
    fs.writeFileSync(path.join(d, 'sub', 'W.luau'), 'local a = "rbxassetid://131663803093201"\nlocal n = 12345678\nlocal x = 1234567890123456789');
    fs.writeFileSync(path.join(d, 'notes.txt'), '999999999999');
    const m = scanCodeIds(d);
    assert.deepEqual([...m.keys()], ['131663803093201']);
    assert.deepEqual(m.get('131663803093201'), ['sub/W.luau']);
  } finally { fs.rmSync(d, {recursive: true, force: true}); }
});

import {MERGE_IDS} from '../tools/asset-overview.mjs';
test('MERGE_IDS targets are the merged catalogue entries', () => {
  for (const to of Object.values(MERGE_IDS)) assert.ok(Object.values(MERGE_ENTRIES).includes(to));
});

import {extraWeaponEntries} from '../tools/asset-overview.mjs';
test('extraWeaponEntries: unclaimed built weapon files only, ignores empty files and non-weapons', () => {
  const b = new Map([
    ['eldoria-weapon-a-v1', [{bytes: 5}]], ['eldoria-weapon-b-v1', [{bytes: 5}]], ['eldoria-weapon-c-v1', [{bytes: 0}]],
    ['env-hum-int-weapon-stand', [{bytes: 5}]], ['eldoria-ashlands-kit', [{bytes: 5}]],
  ]);
  assert.deepEqual(extraWeaponEntries(b, new Set(['eldoria-weapon-a-v1'])), ['eldoria-weapon-b-v1']);
});
test('o15 is aliased for file and picture', () => {
  assert.deepEqual(BLEND_ALIASES['planned-weapon-o15'], ['eldoria-weapon-staff-orc-druid-v1']);
  assert.ok(BLENDER_ALIASES['planned-weapon-o15']);
});

import {renderHtml} from '../tools/asset-overview.mjs';

function renderedData(entries, picks) {
  const e = entries.map(x => ({id: x.id, kategorie: 'Vegetation', katalogKategorie: null, zusammenfassung: null, voelker: [], lizenz: 'x', blender: {state: 'ja', files: []}, roblox: {state: 'nein', ids: []}, karte: {state: 'nicht', count: 0}, geplant: x.geplant, spielcode: {}, imKatalog: true}));
  const result = {erzeugt: '2026-01-01T00:00:00Z', schnappschuss: {version: 1, datum: 'd', place: 'p'}, zusammenfassung: Object.fromEntries(CATS.map(c => [c, {gesamt: 0, blender: {}, roblox: {}, karte: {}}])), platzhalter: {arten: 0, instanzenInDerWelt: 0, liste: []}, nichtZugeordnet: {blenderOhneKatalog: [], robloxOhneKatalog: [], schnappschussOhneKatalog: []}, eintraege: e};
  const html = renderHtml(result, {picks: new Map(picks), b64: ['AAAA']});
  return JSON.parse(/<script id="d" type="application\/json">([\s\S]*?)<\/script>/.exec(html)[1]);
}

test('page data: planned flag and in-game index are separate keys', () => {
  const d = renderedData([{id: 'a', geplant: true}, {id: 'b'}, {id: 'c'}], [['a', {}], ['b', {gi: 0, g: {quelle: 'unbekannt', date: '2026-01-01'}}], ['c', {gi: 0, g: {quelle: 'welt'}}]]);
  const by = Object.fromEntries(d.e.map(x => [x.i, x]));
  assert.equal(by.a.gp, 1); assert.equal(by.a.ig, -1);
  assert.equal(by.b.gp, 0); assert.equal(by.b.ig, 0);
  assert.equal(by.c.gp, 0);
});

test('page data: every in-game source has a label, so no caption says undefined', () => {
  const d = renderedData([{id: 'b'}, {id: 'c'}], [['b', {gi: 0, g: {quelle: 'unbekannt'}}], ['c', {gi: 0, g: {quelle: 'studio'}}]]);
  for (const e of d.e) assert.ok(typeof d.gl[e.gq] === 'string' && d.gl[e.gq].length, `label for ${e.gq}`);
  assert.equal(d.gl.unbekannt, 'Spielbild (Herkunft nicht angegeben)');
});

test('page data: in-game note (quelle - hinweis) is carried for the tooltip', () => {
  const d = renderedData([{id: 'b'}], [['b', {gi: 0, g: {quelle: 'welt', note: 'Q - H'}}]]);
  assert.equal(d.e[0].gq, 'welt');
  assert.equal(d.e[0].gn, 'Q - H');
});

test('page data: design picture index, caption and reason are carried', () => {
  const d = renderedData([{id: 'a'}, {id: 'b'}], [['a', {di: 0, d: {caption: 'Stadthaus', reason: null}}], ['b', {di: -1, d: {caption: '', reason: 'kein Designbild (Datei fehlt)'}}]]);
  assert.equal(d.e[0].dp, 0); assert.equal(d.e[0].dc, 'Stadthaus'); assert.equal(d.e[0].dr, null);
  assert.equal(d.e[1].dp, -1); assert.match(d.e[1].dr, /Datei fehlt/);
});
