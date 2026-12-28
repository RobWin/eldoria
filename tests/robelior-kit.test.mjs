import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {validateSidecar} from '../tools/model-catalog.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const FILES = [
  {parts: 'assets/characters/robelior-kit.parts.json', sidecar: 'characters-robelior-kit-v1', owners: ['character', 'weapons']},
  {parts: 'assets/characters/robelior-clothing.parts.json', sidecar: 'characters-robelior-clothing-v1', owners: ['clothing']},
];
const files = FILES.map(f => ({...f, data: JSON.parse(text(f.parts))}));
const kit = {...files[0].data, parts: files.flatMap(f => f.data.parts)};
const SLOT_OWNER = {
  body: 'character', head: 'character', face: 'character', hair: 'character', beard: 'character', ears: 'character', skin: 'character', hands: 'character',
  torso: 'clothing', legs: 'clothing', boots: 'clothing', shoulders: 'clothing', bracers: 'clothing', gloves: 'clothing', belt: 'clothing',
  cape: 'clothing', helmet: 'clothing', hood: 'clothing', backpack: 'clothing', accessory: 'clothing',
  weapon: 'weapons', shield: 'weapons',
};
const RACES = ['human', 'elf', 'dwarf', 'orc'];
const SHEETS = Object.fromEntries([...[11, 12, 13, 14, 15, 16, 17, 18, 19].map(n => `sheet-${n}`), ...[1, 2, 3, 4].map(n => `clothing-armor-kit-${n}`)].map(s => [s, true]));
const idsFile = text('assets/catalog/roblox-asset-ids.md');
const isDate = d => /^\d{4}-\d{2}-\d{2}$/.test(d);
const nonEmpty = v => typeof v === 'string' && v.trim() !== '';

test('sidecars point at their parts files and are valid; each file holds only its owners', () => {
  for (const f of files) {
    const sidecar = JSON.parse(text(`assets/catalog/models/${f.sidecar}.json`));
    assert.equal(sidecar.parts, f.parts);
    assert.deepEqual(validateSidecar(sidecar, `${f.sidecar}.json`), []);
    assert.equal(f.data.kit, 'robelior-kit');
    assert.deepEqual(f.data.owners, f.owners);
    for (const p of f.data.parts) assert.ok(f.owners.includes(p.owner), `${p.id}: owner ${p.owner} not allowed in ${f.parts}`);
  }
});

test('ids and mesh names are unique; slots, owners, races and sheets are known', () => {
  const ids = kit.parts.map(p => p.id);
  assert.equal(new Set(ids).size, ids.length);
  const meshes = kit.parts.flatMap(p => p.meshes);
  assert.equal(new Set(meshes).size, meshes.length);
  for (const p of kit.parts) {
    assert.ok(p.id.startsWith(`${p.slot}.`), `${p.id}: id must start with its slot`);
    assert.ok(Object.hasOwn(SLOT_OWNER, p.slot), `${p.id}: unknown slot ${p.slot}`);
    assert.equal(p.owner, SLOT_OWNER[p.slot], `${p.id}: owner for slot ${p.slot}`);
    assert.ok(Array.isArray(p.fits) && p.fits.length > 0 && p.fits.every(r => RACES.includes(r)), `${p.id}: fits`);
    assert.equal(new Set(p.fits).size, p.fits.length, `${p.id}: duplicate race`);
    assert.deepEqual(Object.keys(p.fitting).sort(), [...p.fits].sort(), `${p.id}: one fitting note per race`);
    for (const note of Object.values(p.fitting)) assert.ok(nonEmpty(note));
    assert.ok(SHEETS[p.sheet], `${p.id}: unknown sheet ${p.sheet}`);
    assert.ok(Array.isArray(p.meshes) && p.meshes.every(nonEmpty));
    if (p.reference) assert.ok(fs.existsSync(new URL(`../${p.reference}`, import.meta.url)), `${p.id}: reference file`);
  }
  for (const o of ['character', 'clothing', 'weapons']) assert.ok(kit.parts.some(p => p.owner === o), o);
});

test('orc items state the 1.2-1.3x fitting', () => {
  for (const p of kit.parts.filter(p => p.fits.includes('orc') && !['face', 'skin', 'hair', 'beard', 'ears'].includes(p.slot)))
    assert.match(p.fitting.orc, /1\.2|robust|own mesh|heavier/i, p.id);
});

test('the three states follow their rules', () => {
  for (const p of kit.parts) {
    const {blender, uploaded, usable} = p.states;
    assert.ok(kit.states.blender.includes(blender.state), `${p.id}: blender state`);
    assert.ok(kit.states.uploaded.includes(uploaded.state), `${p.id}: uploaded state`);
    assert.ok(kit.states.usable.includes(usable.state), `${p.id}: usable state`);
    if (blender.blend) assert.ok(fs.existsSync(new URL(`../${blender.blend}`, import.meta.url)), `${p.id}: .blend missing`);
    if (blender.state === 'in-progress') assert.ok(nonEmpty(blender.evidence), `${p.id}: in-progress needs evidence`);
    if (blender.state === 'done') {
      assert.ok(nonEmpty(blender.blend), `${p.id}: blender done needs a .blend`);
      assert.ok(p.meshes.length > 0 || ['face', 'skin'].includes(p.slot), `${p.id}: blender done needs mesh names`);
      assert.ok(nonEmpty(blender.evidence));
    }
    if (uploaded.state === 'done') {
      assert.equal(blender.state, 'done', `${p.id}: upload needs a finished Blender source`);
      assert.match(uploaded.assetId, /^\d+$/, `${p.id}: assetId`);
      assert.ok(idsFile.includes(uploaded.assetId), `${p.id}: assetId ${uploaded.assetId} not in roblox-asset-ids.md`);
      assert.match(uploaded.sha256, /^[0-9a-f]{64}$/, `${p.id}: SHA-256 of the uploaded file`);
      assert.ok(nonEmpty(uploaded.moderation) && isDate(uploaded.date), `${p.id}: moderation and date`);
    }
    if (usable.state === 'done') {
      assert.equal(uploaded.state, 'done', `${p.id}: usable needs uploaded`);
      assert.equal(uploaded.moderation, 'Approved', `${p.id}: usable needs Approved`);
      assert.ok(nonEmpty(usable.place) && isDate(usable.date) && nonEmpty(usable.evidence), `${p.id}: usable needs place, date, evidence`);
    }
  }
});
