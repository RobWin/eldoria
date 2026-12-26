import test from 'node:test';
import assert from 'node:assert/strict';
import {pickFromFiles, pickBlender, pickRoblox, sharedIds, duplicateHashes, rejectReason, isPng, matchIngame, ingameSource, ingameNote, ingameKey, scanIngame, NO_MESH, NO_AUDIO, NO_SUPERSEDED, NO_COLLISION, BUNDLE_LABEL} from '../tools/asset-pictures.mjs';

const f = (name, mtime = 1) => ({name, mtime});
const dir = (base, files, workbench = [], root = '/r') => ({kind: 'dir', base, abs: `/r/assets/previews/${base}`, files, workbench, root});
const entry = (id, ids, extra = {}) => ({id, kategorie: 'Requisiten', katalogKategorie: 'prop', roblox: {ids}, ...extra});
const rid = (type, id, state = 'current', name = null) => ({type, id, state, name});

test('render order: three-quarter, front, standing variants; nothing else', () => {
  assert.equal(pickFromFiles(['front.png', 'three-quarter.png']), 'three-quarter.png');
  assert.equal(pickFromFiles(['standing-front.png', 'front.png']), 'front.png');
  assert.equal(pickFromFiles(['standing-front.png', 'standing-three-quarter.png']), 'standing-three-quarter.png');
  assert.equal(pickFromFiles(['head-front.png', 'lineup-front.png', 'icon.png', 'sheet.png']), null);
});

test('blender: exact directory name or eldoria- prefix, case-insensitive', () => {
  const c = [dir('eldoria-prop-barrel', [f('front.png')]), dir('prop-crate', [f('front.png')])];
  assert.ok(pickBlender('prop-barrel', c));
  assert.ok(pickBlender('Prop-Crate', c));
  assert.equal(pickBlender('prop-crate-large', c), null, 'no prefix match');
  assert.equal(pickBlender('prop', c), null, 'no substring match');
  assert.equal(pickBlender('barrel', c), null);
});

test('blender: flat file only when named exactly <id>.png', () => {
  const c = [{kind: 'file', base: 'orc-house-a', abs: '/r/assets/previews/orc_houses/orc-house-a.png', mtime: 5, root: '/r'}];
  assert.ok(pickBlender('orc-house-a', c));
  assert.equal(pickBlender('orc-house', c), null);
  assert.equal(pickBlender('orc-house-a-ruin', c), null);
});

test('blender: no head/lineup/sheet files, workbench is the labelled fallback', () => {
  assert.equal(pickBlender('x', [dir('x', [f('head-front.png'), f('lineup-front.png'), f('sheet.png')])]), null);
  const wb = pickBlender('x', [dir('x', [f('sheet.png')], [f('front.png', 9)])]);
  assert.equal(wb.workbench, true);
  assert.match(wb.path.replaceAll('\\', '/'), /x\/workbench\/front\.png$/);
});

test('blender: real render beats workbench, newest wins across worktrees', () => {
  const c = [dir('x', [], [f('front.png', 99)]), dir('x', [f('front.png', 10)], [], '/a'), dir('eldoria-x', [f('three-quarter.png', 20)], [], '/b')];
  const p = pickBlender('x', c);
  assert.equal(p.workbench, false);
  assert.equal(p.mtime, 20);
});

test('roblox: collision model is never picked, not even as fallback', () => {
  const e = entry('env-house', [rid('Model', '1', 'current', 'collision'), rid('Model', '2', 'current', 'visual')]);
  assert.equal(pickRoblox(e).id, '2');
  const only = entry('env-house', [rid('Model', '1', 'current', 'collision')]);
  const r = pickRoblox(only);
  assert.equal(r.id, null);
  assert.equal(r.reason, NO_COLLISION);
});

test('roblox: mesh, audio, superseded give no picture', () => {
  assert.equal(pickRoblox(entry('a', [rid('Mesh', '1')])).reason, NO_MESH);
  assert.equal(pickRoblox(entry('a', [rid('Model', '1', 'superseded'), rid('Mesh', '2', 'superseded')])).reason, NO_SUPERSEDED);
  assert.equal(pickRoblox({id: 's', kategorie: 'Effekte/Texturen', roblox: {ids: [rid('Audio', '3')]}}).reason, NO_AUDIO);
  assert.equal(pickRoblox(entry('a', [rid('Model', '1', 'superseded'), rid('Mesh', '2')])).id, null);
});

test('roblox: texture entries use a current Image', () => {
  const r = pickRoblox({id: 't', kategorie: 'Effekte/Texturen', roblox: {ids: [rid('Image', '7'), rid('Image', '8', 'superseded')]}});
  assert.equal(r.id, '7');
  assert.deepEqual(r.labels, []);
});

test('roblox: several current models prefer "visual" and say 1 von N', () => {
  const r = pickRoblox(entry('a', [rid('Model', '1', 'current', 'collision'), rid('Model', '2', 'current', 'visual'), rid('Model', '3', 'current', 'other')]));
  assert.equal(r.id, '2');
  const m = pickRoblox(entry('b', [rid('Model', '1'), rid('Model', '2'), rid('Model', '3')]));
  assert.equal(m.id, '1');
  assert.deepEqual(m.labels, ['1 von 3']);
});

test('roblox: bundle label for kit/set/roster names and shared ids', () => {
  assert.ok(pickRoblox(entry('greenvale-kit-a', [rid('Model', '1')])).labels.includes(BUNDLE_LABEL));
  assert.ok(pickRoblox(entry('characters-hero-dwarf-v1', [rid('Model', '1')], {katalogKategorie: 'character-kit'})).labels.includes(BUNDLE_LABEL));
  assert.ok(pickRoblox(entry('thing', [rid('Model', '1', 'current', 'prop set')])).labels.includes(BUNDLE_LABEL));
  assert.deepEqual(pickRoblox(entry('barrel', [rid('Model', '1')])).labels, []);
  const es = [entry('a', [rid('Model', '9')]), entry('b', [rid('Model', '9')])];
  assert.ok(pickRoblox(es[0], sharedIds(es)).labels.includes(BUNDLE_LABEL));
});

test('download validation: only Completed + 200 + image/* + PNG signature', () => {
  const png = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]), Buffer.alloc(32)]);
  assert.equal(isPng(png), true);
  const ok = {state: 'Completed', status: 200, contentType: 'image/png', bytes: png};
  assert.equal(rejectReason(ok), null);
  assert.ok(rejectReason({...ok, state: 'Pending'}));
  assert.ok(rejectReason({...ok, status: 503}));
  assert.ok(rejectReason({...ok, contentType: 'text/html'}));
  assert.ok(rejectReason({...ok, bytes: Buffer.from('<html>503 Service Unavailable</html> padding padding')}));
});

test('identical hash across different asset ids is a placeholder and rejected', () => {
  const {rejected, groups} = duplicateHashes(new Map([['1', 'aa'], ['2', 'bb'], ['3', 'aa'], ['4', 'cc']]));
  assert.deepEqual([...rejected.keys()].sort(), ['1', '3']);
  assert.equal(groups.length, 1);
  assert.deepEqual(groups[0].ids, ['1', '3']);
});

const F = (name, mtime = 1, size = 10) => ({name, abs: '/x/' + name, mtime, size});

test('ingame: exact id match only, json files are not pictures, strangers are listed', () => {
  const r = matchIngame([F('oak-a.png'), F('Oak-B.png'), F('oak-c.jpg'), F('oak-d.jpeg'), F('quellen.json'), F('ingame-liste.json'), F('oak-a-2.png'), F('oak-e.txt')], ['oak-a', 'oak-b', 'oak-c', 'oak-d', 'oak-e']);
  assert.deepEqual([...r.picks.keys()].sort(), ['oak-a', 'oak-c', 'oak-d']);
  assert.deepEqual(r.unmatched, ['Oak-B.png', 'oak-a-2.png']);
});

test('ingame: png and jpg for one id, newest wins', () => {
  const r = matchIngame([F('a.png', 5), F('a.jpg', 9)], ['a']);
  assert.equal(r.picks.get('a').name, 'a.jpg');
});

test('ingame: source label welt/studio, anything else is unbekannt', () => {
  const q = {a: 'welt', b: 'studio', c: 'foto', d: 3};
  assert.deepEqual(['a', 'b', 'c', 'd', 'e'].map(i => ingameSource(q, i)), ['welt', 'studio', 'unbekannt', 'unbekannt', 'unbekannt']);
  assert.equal(ingameSource(null, 'a'), 'unbekannt');
  assert.equal(ingameSource({toString: 'welt'}, 'toString'), 'welt');
  assert.equal(ingameSource({}, 'constructor'), 'unbekannt');
});

test('ingame: cache key changes with mtime and size', () => {
  const k = ingameKey(F('a.png', 1, 10));
  assert.equal(k, ingameKey(F('a.png', 1, 10)));
  assert.notEqual(k, ingameKey(F('a.png', 2, 10)));
  assert.notEqual(k, ingameKey(F('a.png', 1, 11)));
});

test('ingame: scan tolerates a missing folder and a broken quellen.json', async () => {
  const fs = await import('node:fs'), os = await import('node:os'), pth = await import('node:path');
  assert.deepEqual(scanIngame('/does/not/exist'), {files: [], sources: {}});
  const d = fs.mkdtempSync(pth.join(os.tmpdir(), 'ig-'));
  fs.writeFileSync(pth.join(d, 'quellen.json'), '{kaputt');
  fs.writeFileSync(pth.join(d, 'a.png'), 'x');
  const r = scanIngame(d);
  assert.deepEqual(r.files.map(f => f.name).sort(), ['a.png', 'quellen.json']);
  assert.deepEqual(r.sources, {});
  fs.rmSync(d, {recursive: true});
});

test('ingame: quellen.json object form uses art; fehlt and junk are unbekannt; tooltip from quelle + hinweis', () => {
  const q = {a: {art: 'welt', quelle: 'Q', hinweis: 'H'}, b: {art: 'studio'}, c: {art: 'fehlt', quelle: 'x'}, d: {art: 5}, e: 'welt'};
  assert.deepEqual(['a', 'b', 'c', 'd', 'e'].map(i => ingameSource(q, i)), ['welt', 'studio', 'unbekannt', 'unbekannt', 'welt']);
  assert.equal(ingameNote(q, 'a'), 'Q - H');
  assert.equal(ingameNote(q, 'b'), '');
  assert.equal(ingameNote(q, 'e'), '');
  assert.equal(ingameNote(q, 'zzz'), '');
});
