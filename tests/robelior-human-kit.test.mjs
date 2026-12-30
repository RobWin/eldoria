import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {spawnSync} from 'node:child_process';
import {tmpdir} from 'node:os';
import {join} from 'node:path';

const read = f => fs.readFileSync(new URL(`../${f}`, import.meta.url), 'utf8').replaceAll('\r\n', '\n');
const FILES = {base: 'src/server/KitManifestRobeliorHumanM.luau', knight: 'src/server/KitManifestRobeliorHumanMKnight.luau', leather: 'src/server/KitManifestRobeliorHumanMLeather.luau'};
const EXPORTS = {export_robelior_kit: ['base', 'knight'], export_robelior_leather: ['leather']};
const NAME = /^[a-z]+__[a-z_0-9]+__(Head|UpperTorso|LowerTorso|(Left|Right)(UpperArm|LowerArm|Hand|UpperLeg|LowerLeg|Foot))__(skin|hair|fixed)$/;
const meshesOf = text => [...text.matchAll(/^\t\t([A-Za-z0-9_]+__\w+) = \{\n([\s\S]*?)\n\t\t\},$/gm)].map(([, name, body]) => ({name, triangles: Number(body.match(/triangles = (\d+)/)[1])}));
const manifests = Object.fromEntries(Object.entries(FILES).map(([k, f]) => [k, meshesOf(read(f))]));

test('robelior human kit: names follow the rule, no duplicate keys across fragments, every mesh under 20000 triangles', () => {
  const all = Object.values(manifests).flat();
  for (const list of Object.values(manifests)) assert.ok(list.length > 20);
  for (const m of all) {
    assert.match(m.name, NAME, m.name);
    assert.ok(m.name.length <= 63, m.name);
    assert.ok(m.triangles > 0 && m.triangles < 20000, `${m.name}: ${m.triangles}`);
  }
  assert.equal(new Set(all.map(m => m.name)).size, all.length, 'duplicate mesh key');
});

test('robelior human kit: required meshes and fragment keys', () => {
  const names = new Set(manifests.base.map(m => m.name));
  for (const n of ['body__base__LeftUpperArm__skin', 'body__base__RightUpperArm__skin', 'body__base__LeftFoot__skin', 'face__human_m_smirk__Head__skin']) assert.ok(names.has(n), n);
  const base = read(FILES.base), fragments = [read(FILES.knight), read(FILES.leather)];
  for (const k of ['race', 'label', 'glb', 'body', 'meshes', 'bodyVariants', 'slots', 'skinTones', 'presets']) assert.match(base, new RegExp(`^\\t${k} = `, 'm'), k);
  for (const fragment of fragments) {
    for (const k of ['race', 'glb', 'meshes', 'slots']) assert.match(fragment, new RegExp(`^\\t${k} = `, 'm'), k);
    assert.doesNotMatch(fragment, /^\tbody = /m);
  }
});

test('robelior human kit: mesh names of the parts file exist in the manifests, and only character-owned ids carry them', () => {
  const names = new Set([...manifests.base, ...manifests.knight].map(m => m.name));
  const kit = JSON.parse(read('assets/characters/robelior-kit.parts.json'));
  const exported = kit.parts.flatMap(p => p.meshes).filter(m => m.includes('__'));
  assert.ok(exported.length > 20);
  for (const m of exported) assert.ok(names.has(m), `${m} is not in a manifest`);
  for (const p of kit.parts.filter(p => p.meshes.some(m => m.includes('__')))) assert.equal(p.owner, 'character', p.id);
  const clothing = JSON.parse(read('assets/characters/robelior-clothing.parts.json'));
  for (const p of clothing.parts) assert.ok(p.meshes.every(m => !m.includes('__')), `${p.id}: clothing states are owned by the clothing session`);
  for (const p of kit.parts.filter(p => p.states.blender.state === 'done')) assert.ok(p.states.blender.blend && fs.existsSync(new URL(`../${p.states.blender.blend}`, import.meta.url)), p.id);
});

const blender = [process.env.BLENDER, process.env.BLENDER_EXE, 'blender'].filter(Boolean).find(c => spawnSync(c, ['--version'], {encoding: 'utf8'}).status === 0);

test('robelior human kit: the committed manifests are not stale (needs Blender, run through mise)', t => {
  if (!blender) return t.skip('no Blender on PATH (run through mise)');
  const dir = fs.mkdtempSync(join(tmpdir(), 'eldoria-robelior-kit-'));
  try {
    for (const [script, kinds] of Object.entries(EXPORTS)) {
      const run = spawnSync(blender, ['--background', '--factory-startup', '--disable-autoexec', '--python-exit-code', '1', '--python',
        `tools/gen/characters/${script}.py`, '--', '--out', dir, '--manifests', dir], {encoding: 'utf8', maxBuffer: 64e6});
      assert.equal(run.status, 0, run.stdout.slice(-3000) + run.stderr.slice(-3000));
      for (const kind of kinds) {
        const f = FILES[kind], g = `kit_robelior_human_m_${kind}.glb`;
        assert.equal(fs.readFileSync(join(dir, f.split('/').pop()), 'utf8').replaceAll('\r\n', '\n'), read(f), `${f} is stale`);
        assert.ok(fs.statSync(join(dir, g)).size < 20e6, g);
      }
    }
  } finally {
    fs.rmSync(dir, {recursive: true, force: true});
  }
});

test('robelior human kit: every hair mesh stays under 12000 triangles', () => {
  const hair = manifests.base.filter(m => m.name.startsWith('hairstyle__'));
  assert.ok(hair.length >= 4, 'four hairstyles expected');
  for (const m of hair) assert.ok(m.triangles < 12000, `${m.name}: ${m.triangles} triangles`);
});
