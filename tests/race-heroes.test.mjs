import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {adaptSpec, buildCatalog} from '../tools/model-catalog.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const spec = JSON.parse(text('assets/specs/characters-race-heroes-v1.json'));
const weaponDefs = text('src/shared/Eldoria/WeaponDefs.luau');
const weaponIds = new Set([...weaponDefs.matchAll(/\bid = "([A-Za-z0-9_]+)"/g)].map(m => m[1]));

test('every hero preset names a weapon that exists in WeaponDefs', () => {
  assert.ok(weaponIds.has('AxeOrcWar'), 'sanity: the id regex finds known weapons');
  for (const r of spec.recipes) {
    assert.equal(r.role, 'hero');
    assert.ok(weaponIds.has(r.weaponId), `${r.id}: weaponId ${r.weaponId} is not in WeaponDefs.luau`);
    assert.ok(r.weaponClass, `${r.id}: weaponClass`);
    assert.equal(r.weaponInModel, false, 'the weapon is not part of the model');
  }
});

test('orc hero: two-handed axe, hands from hands.py at scale 1, strict QA', () => {
  const r = spec.recipes.find(x => x.id === 'hero_orc_v1');
  assert.equal(r.weaponClass, 'axe');
  assert.equal(r.twoHanded, true);
  assert.equal(r.bodyStyles.LeftHand, 'hero_grip');
  assert.equal(r.bodyStyles.RightHand, 'hero_grip');
  assert.equal(spec.bodyTypes[r.bodyType].scalesByPart.LeftHand.join(), '1,1,1');
  assert.equal(spec.bodyTypes[r.bodyType].scalesByPart.RightHand.join(), '1,1,1');
  assert.equal(r.hands.right, 'hand_geo output unchanged');
  assert.equal(r.hands.left, 'mirrored_x of the right hand');
  assert.ok(r.triangles <= spec.budgets.maxCharacterTriangles);
  assert.equal(spec.qa.strict, true);
  assert.deepEqual(spec.qa.moduleErrors, []);
  assert.deepEqual(spec.qa.acceptedFindings, [], 'no accepted QA findings: every finding is an error');
  assert.ok(r.colours.materialsUsed.every(m => !/rust/i.test(m)), 'no baked rust material');
});

test('hero modules respect the per-module budgets (part 2000, shell 1500, character 30000)', () => {
  assert.equal(spec.budgets.maxBodyPartTriangles, 2000);
  assert.equal(spec.budgets.maxShellTriangles, 1500);
  assert.equal(spec.budgets.maxCharacterTriangles, 30000);
  for (const m of spec.modules) {
    const cap = m.kind === 'body' ? spec.budgets.maxBodyPartTriangles : m.kind === 'shell' ? spec.budgets.maxShellTriangles : spec.budgets.maxAccessoryTriangles;
    assert.ok(m.triangles <= cap, m.id);
  }
});

test('catalogue adapter tags hero kits and lists the presets', () => {
  const rec = adaptSpec('characters-race-heroes-v1', spec)['characters-race-heroes-v1'];
  assert.ok(rec.tags.includes('hero'));
  assert.deepEqual(rec.pieces.map(p => p.name), spec.recipes.map(r => r.id));
  const plain = adaptSpec('k', {...spec, id: 'k', recipes: spec.recipes.map(r => ({...r, role: 'enemy'}))}).k;
  assert.ok(!plain.tags.includes('hero'));
  assert.ok(buildCatalog().some(r => r.id === 'characters-race-heroes-v1'));
});
