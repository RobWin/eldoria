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
  // accepted findings are named, capped and reasoned; anything else is an error (generator fails the build)
  assert.deepEqual(spec.qa.acceptedFindings.map(f => f.id).sort(), ['orc-hand-wrist-ball-left', 'orc-hand-wrist-ball-right']);
  for (const f of spec.qa.acceptedFindings) {
    assert.equal(f.radius, 0.2);
    assert.match(f.attachment, /^(Left|Right)WristRigAttachment$/);
    assert.ok(f.outside > 0 && f.outside <= f.maxOutside, `${f.id}: ${f.outside} within cap ${f.maxOutside}`);
    assert.match(f.reason, /orc-specific/);
  }
  assert.deepEqual(spec.qa.acceptedFindings.map(f => f.maxOutside), [20, 20]);
  assert.equal(spec.qa.handQa.ownWristBall.outside, 0, "hands.py's own wrist ball is contained");
  assert.ok(spec.qa.baselineNotUsed.includes('named, capped'));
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

const vmul = (a, b) => a.map((v, i) => v * b[i]);
const near = (a, b, msg) => a.forEach((v, i) => assert.ok(Math.abs(v - b[i]) < 6e-4, `${msg}: ${a} vs ${b}`));

test('hero_orc body type uses ONE frame: the documented origin formula reproduces heroBody', () => {
  const bt = spec.bodyTypes.hero_orc;
  const hb = spec.heroBody.parts;
  const joints = [['LowerTorso', 'UpperTorso', 'Waist'], ['UpperTorso', 'Head', 'Neck']];
  for (const s of ['Left', 'Right']) {
    joints.push(['UpperTorso', `${s}UpperArm`, `${s}Shoulder`], [`${s}UpperArm`, `${s}LowerArm`, `${s}Elbow`],
      [`${s}LowerArm`, `${s}Hand`, `${s}Wrist`], ['LowerTorso', `${s}UpperLeg`, `${s}Hip`],
      [`${s}UpperLeg`, `${s}LowerLeg`, `${s}Knee`], [`${s}LowerLeg`, `${s}Foot`, `${s}Ankle`]);
  }
  assert.equal(joints.length, 14);
  near(bt.partOriginsStuds.LowerTorso, [0, 0, 0], 'root');
  for (const [p, c, j] of joints) {
    const att = `${j}RigAttachment`;
    const ap = bt.scaledAttachmentsStuds[p][att], ac = bt.scaledAttachmentsStuds[c][att];
    assert.ok(ap && ac, `${p}/${c} ${att}`);
    const want = bt.partOriginsStuds[p].map((v, i) => v + ap[i] - ac[i]);
    near(bt.partOriginsStuds[c], want, `origin of ${c}`);
  }
  for (const [p, part] of Object.entries(hb)) {
    const s = bt.scalesByPart[p];
    near(bt.scaledSizesStuds[p], vmul(s, part.sizeStuds), `size ${p}`);
    near(bt.scaledMeshCentreInReferencePartStuds[p], vmul(s, part.centreInReferencePartStuds), `centre ${p}`);
    for (const [k, v] of Object.entries(part.rigAttachmentsInReferenceFrame)) {
      near(bt.scaledAttachmentsStuds[p][k], vmul(s, v), `${p}.${k}`);
    }
  }
  const grip = spec.recipes[0].attachments.weaponGrip;
  near(grip.Left, hb.LeftHand.rigAttachmentsInReferenceFrame.LeftGripAttachment, 'left grip frame');
  near(grip.Right, hb.RightHand.rigAttachmentsInReferenceFrame.RightGripAttachment, 'right grip frame');
});

test('hero joint coverage: every body part, relaxations vs the kit and unresolved failures are listed', () => {
  const rows = spec.qa.jointBalls;
  const has = (part, att) => rows.some(r => r.part === part && r.attachment === att);
  for (const s of ['Left', 'Right']) {
    assert.ok(has('UpperTorso', `${s}ShoulderRigAttachment`), `${s} shoulder on the torso`);
    for (const [part, att] of [[`${s}UpperArm`, `${s}ShoulderRigAttachment`], [`${s}UpperArm`, `${s}ElbowRigAttachment`],
      [`${s}LowerArm`, `${s}ElbowRigAttachment`], [`${s}UpperLeg`, `${s}HipRigAttachment`],
      [`${s}UpperLeg`, `${s}KneeRigAttachment`], [`${s}LowerLeg`, `${s}KneeRigAttachment`],
      [`${s}LowerLeg`, `${s}AnkleRigAttachment`], [`${s}Foot`, `${s}AnkleRigAttachment`],
      [`${s}Hand`, `${s}WristRigAttachment`]]) {
      assert.ok(has(part, att), `${part} ${att}`);
    }
  }
  assert.ok(has('Head', 'NeckRigAttachment') && has('UpperTorso', 'NeckRigAttachment'));
  const rel = spec.heroBody.jointBallRelaxationsVsKit.relaxed;
  const elbow = rel.find(r => r.attachment === 'LeftElbowRigAttachment' && r.part === 'LeftLowerArm');
  const knee = rel.find(r => r.attachment === 'LeftKneeRigAttachment' && r.part === 'LeftUpperLeg');
  assert.deepEqual([elbow.hero, elbow.kit], [[0.2, 1], [0.24, 1.3]]);
  assert.deepEqual([knee.hero, knee.kit], [[0.21, 1], [0.21, 1.3]]);
  assert.ok(rel.every(r => r.kitValuesMeasured.outside > 0), 'a relaxation is only listed where the kit value really fails');
  assert.deepEqual(spec.qa.unresolvedFailures, [], 'the shoulder half ball is contained since the shoulder rows were rebuilt');
  for (const r of rows.filter(r => r.outside)) {
    const named = [...spec.qa.acceptedFindings, ...spec.qa.unresolvedFailures];
    assert.ok(named.some(f => f.module === r.module && f.attachment === r.attachment), `unnamed uncovered ball ${r.module} ${r.attachment}`);
  }
});

test('cross-part shell overlaps: only listed pairs, capped, with reasons, standing and bent', () => {
  const c = spec.qa.crossQa;
  assert.deepEqual(c.poses, ['standing', 'bent']);
  assert.ok(c.allowed.length > 0 && c.allowed.every(a => a.reason && a.capPerModulePair > 0));
  assert.deepEqual(c.unused, []);
  const cap = new Map(c.allowed.map(a => [a.styles.join('|'), a.capPerModulePair]));
  assert.ok(c.overlaps.some(o => o.pose === 'bent'), 'bent pose was checked');
  for (const o of c.overlaps) assert.ok(o.triangles <= cap.get(o.styles.join('|')), JSON.stringify(o));
  assert.ok(c.allowed.some(a => a.styles.includes('hero_tassets') && /KNOWN LIMITATION/.test(a.reason)));
  assert.ok(c.skippedSameStyle.length > 0, 'skipped same-style pairs are recorded');
});

test('no skin is visible in the pauldron zone (arm top and torso side)', () => {
  const rows = Object.values(spec.qa.skinVisibleInShoulderZone.perInstance).flat();
  assert.ok(rows.some(r => r.part === 'LeftUpperArm' && r.checkedFaces > 0));
  assert.ok(rows.some(r => r.part === 'UpperTorso' && r.checkedFaces > 0));
  for (const r of rows) assert.equal(r.visibleFaces, 0, `${r.part} skin visible`);
  const poke = spec.qa.pokeCheck.hero_orc_v1.find(r => r.module.startsWith('hero_pauldron'));
  assert.equal(poke.poking, 0);
});

const openSlots = spec.kit.slots.filter(s => s.open);
const shoulderPiece = style => spec.modules.some(m => m.style === style.split(':')[0] && /UpperArm$/.test(m.r15Part));
const groupOf = s => s.group ?? 'legs';
const product = rows => rows.reduce((acc, s) => acc.flatMap(c => s.options.map(o => ({...c, [s.slot]: o.option}))), [{}]);
const groups = ['legs', 'head', 'torso'].map(g => ({group: g, slots: openSlots.filter(s => groupOf(s) === g)}))
  .map(g => ({...g, combos: product(g.slots)}));

test('kit slot table: open slots and their options, every option is one mesh per part', () => {
  assert.deepEqual(openSlots.map(s => [s.slot, s.options.map(o => o.option)]), [
    ['headgear', ['hero_helm', 'orc_cap', 'orc_topknot', 'orc_mohawk', 'none']],
    ['face', ['brute', 'brute_scar_slash', 'brute_scar_claw']],
    ['torso', ['cuirass_horn', 'cuirass_leather', 'cuirass_open', 'bare_chains', 'ring_fur', 'warlord']],
    ['shins', ['hero_greaves', 'hero_splints', 'none']],
    ['footwear', ['hero_boots', 'boots', 'foot_wraps']]]);
  assert.equal(spec.kit.combinations, product(openSlots).length);
  const ids = new Set(spec.modules.map(m => m.id));
  for (const s of spec.kit.slots) {
    assert.ok(s.options.some(o => o.option === s.default), s.slot);
    for (const o of s.options) {
      if (o.option === 'none') continue;
      assert.ok(Object.keys(o.modules).length > 0, o.option);
      const styles = (o.styles ?? [o.option]).map(x => x.split(':')[0]); // a coupled slot (outfit) lists its styles
      assert.equal(Boolean(s.coupled), Boolean(o.styles), s.slot);
      const built = new Set(Object.values(o.modules).map(id => spec.modules.find(m => m.id === id)?.style));
      if (o.styles) assert.deepEqual([...built].sort(), [...styles].sort(), `${o.option}: every piece of the outfit is built`);
      for (const [key, id] of Object.entries(o.modules)) {
        const part = key.split('.')[0]; // outfits have several modules per part: "<part>.<module slot>"
        assert.ok(ids.has(id), id);
        const style = spec.modules.find(m => m.id === id).style;
        assert.ok(styles.includes(style), `${o.option}: ${id}`);
        const same = spec.modules.filter(m => m.style === style && m.r15Part === part);
        assert.equal(same.length, 1, `${o.option} on ${part} is built exactly once`);
      }
    }
  }
  for (const r of spec.recipes) {
    const wanted = Object.entries(spec.kit.presetPicks[r.id]).filter(([, o]) => o !== 'none')
      .flatMap(([slot, o]) => Object.values(spec.kit.slots.find(s => s.slot === slot).options.find(x => x.option === o).modules));
    const worn = r.moduleIds.filter(id => !id.startsWith('body.') || id.startsWith('body.Head.'));
    assert.deepEqual([...worn].sort(), wanted.sort(), `${r.id} is exactly its picks`);
  }
});

test('kit QA: all combinations and each option alone, no layer or skin shows through, budgets and caps hold', () => {
  const q = spec.qa.kitQa;
  const cases = [...new Set(openSlots.filter(s => s.slot !== 'face')
    .flatMap(s => s.options.flatMap(o => o.styles ? o.styles.filter(x => shoulderPiece(x)) : [o.option])).map(o => o.split(':')[0]))]
    .filter(o => o !== 'none').map(o => `alone-${o}`);
  for (const {group, slots, combos} of groups) {
    const key = c => slots.map(s => c[s.slot] ?? 'none').join('-');
    assert.deepEqual(q.combinations.filter(c => c.group === group).map(c => key(c.picks)).sort(), combos.map(key).sort(), group);
    cases.push(...combos.map(c => `kit-${group === 'legs' ? '' : `${group}-`}${key(c)}`));
  }
  assert.equal(cases.length, 14 + 9 + 15 + 6);
  assert.ok(Math.max(...q.combinations.map(c => c.triangles), q.triangleMaximum.maximum) <= 30000);
  for (const id of cases) {
    if (!/none|topknot|mohawk/.test(id)) assert.ok(q.bodyPokes[id].checked > 0, id); // hair and empty slots declare no coverage
    assert.equal(q.bodyPokes[id].poking, 0, id);
    assert.deepEqual(q.layerPokes[id], [], id);
    if (id.startsWith('kit-')) for (const n of Object.values(q.skinVisible[id] ?? {})) assert.equal(n, 0, `${id}: skin on lower leg or foot`);
  }
  for (const c of groups[0].combos) assert.ok(q.skinVisible[`kit-${c.shins}-${c.footwear}`], 'leg skin was checked');
  assert.ok(q.visibility.rays > 0);
  assert.equal(q.visibility.lowerLayerSeen, 0);
  const options = new Set(cases.filter(c => c.startsWith('alone-')).map(c => c.slice(6)));
  assert.equal(q.modules.length, spec.modules.filter(m => options.has(m.style)).length);
  for (const m of q.modules) {
    assert.ok(m.bulkStuds <= m.bulkCapStuds, m.module);
    const off = m.innerSurfaceMaxOffBodyStuds ?? m.deepestVertexOffBodyStuds;
    assert.ok(off <= (m.module.startsWith('hero_pauldron') ? 0.02 : 0), `${m.module} floats over the body`);
  }
});

test('kit pairs: overlaps are capped per option pair and scope, same body part included', () => {
  const p = spec.qa.kitQa.pairs;
  assert.deepEqual(p.poses, ['standing', 'bent']);
  const cap = new Map(p.allowed.map(a => [[...a.styles, a.scope].join('|'), a.capPerModulePair]));
  assert.ok(p.allowed.every(a => a.reason && a.capPerModulePair > 0));
  assert.ok(p.overlaps.some(o => o.scope === 'same') && p.overlaps.some(o => o.pose === 'bent'));
  assert.ok(!p.overlaps.some(o => o.scope === 'legs'), 'left and right leg gear never touch');
  for (const o of p.overlaps) assert.ok(o.triangles <= cap.get([...o.styles, o.scope].join('|')), JSON.stringify(o));
});

// --------------------------------------------------------------------------- dwarf hero (own spec, own process)
const dwarf = JSON.parse(text('assets/specs/characters-hero-dwarf-v1.json'));
const dr = dwarf.recipes[0];

test('dwarf hero: the thane first plus eight kit presets, bearded axe, dwarf hands at scale 1, strict QA within budgets', () => {
  assert.deepEqual(dwarf.recipes.map(r => r.id), ['hero_dwarf_v1', 'dwarf_forgemaster_v1', 'dwarf_journeyman_v1', 'dwarf_prospector_v1',
    'dwarf_snowranger_v1', 'dwarf_hearthguard_v1', 'dwarf_deepwarden_v1', 'dwarf_elder_v1', 'dwarf_ironwatch_v1']);
  assert.equal(dwarf.race, 'Dwarf');
  assert.equal(dr.role, 'hero');
  assert.equal(dr.weaponClass, 'axe');
  assert.equal(dr.weaponId, 'AxeDwarfBearded');
  assert.ok(weaponIds.has(dr.weaponId));
  assert.equal(dr.twoHanded, true);
  assert.equal(dr.weaponInModel, false);
  assert.equal(dwarf.qa.handQa.race, 'dwarf');
  assert.equal(dwarf.qa.handQa.pose, 'grip');
  assert.deepEqual(dwarf.qa.handQa.errors, []);
  for (const s of ['Left', 'Right']) {
    assert.equal(dr.bodyStyles[`${s}Hand`], 'hero_grip');
    assert.equal(dwarf.bodyTypes.hero_dwarf.scalesByPart[`${s}Hand`].join(), '1,1,1');
  }
  assert.equal(dwarf.qa.strict, true);
  assert.deepEqual(dwarf.qa.moduleErrors, []);
  assert.deepEqual(dwarf.qa.unresolvedFailures, []);
  assert.deepEqual(dwarf.qa.crossQa.unused, []);
  assert.ok(Math.max(...dwarf.qa.kitQa.combinations.map(c => c.triangles), dwarf.qa.kitQa.triangleMaximum.maximum) <= 30000);
  for (const r of dwarf.recipes) {
    assert.ok(weaponIds.has(r.weaponId) && r.role === 'hero' && r.weaponInModel === false && r.triangles <= 30000, r.id);
  }
  for (const m of dwarf.modules) {
    const cap = m.r15Part === 'Head' && m.kind === 'body' ? 3000 : {body: 2000, shell: 1500, accessory: 4000}[m.kind];
    assert.ok(m.triangles <= cap, `${m.id}: ${m.triangles}`);
  }
});

test('dwarf hero: no orc exception, colour or head carries over', () => {
  for (const f of dwarf.qa.acceptedFindings) assert.match(f.id, /^dwarf-hand-wrist-ball-/);
  assert.ok(!JSON.stringify(dwarf.qa.crossQa.allowed).includes('hero_mantle'));
  assert.equal(dr.skinTone, 'dwarf_ruddy');
  assert.deepEqual(Object.keys(dwarf.skinTones).sort(), ['dwarf_dark', 'dwarf_fair', 'dwarf_ruddy', 'dwarf_tan']);
  assert.equal(dr.bodyStyles.Head, 'dwarf_broadnose');
  for (const r of dwarf.recipes) {
    assert.ok(r.colours.materialsUsed.every(m => !m.startsWith('Orc_Body_') && !/OrcV_Skin(Dark)?_(?!dwarf_)/.test(m)), r.id);
    assert.equal(r.bodyStyles.Head, 'dwarf_broadnose', r.id);
  }
  assert.ok(!spec.modules.some(m => /dwarf/.test(m.id)) && !dwarf.modules.some(m => /hero_orc/.test(m.id)));
});

test('dwarf hero: skull top about 4.6 studs, shorter than the orc, joint chain in one frame', () => {
  const top = (s, bt, half) => {
    const b = s.bodyTypes[bt];
    const sole = b.partOriginsStuds.LeftFoot[1] + b.scaledMeshCentreInReferencePartStuds.LeftFoot[1] - b.scaledSizesStuds.LeftFoot[1] / 2;
    return b.partOriginsStuds.Head[1] + half * b.scalesByPart.Head[1] - sole;
  };
  const h = top(dwarf, 'hero_dwarf', 0.591);
  assert.ok(Math.abs(h - 4.6) < 0.08, `skull top ${h}`);
  assert.ok(h < top(spec, 'hero_orc', 0.591) - 0.5);
  const b = dwarf.bodyTypes.hero_dwarf;
  for (const [p, c, j] of [['LowerTorso', 'UpperTorso', 'Waist'], ['UpperTorso', 'Head', 'Neck'], ['LeftUpperLeg', 'LeftLowerLeg', 'LeftKnee'],
    ['LeftLowerLeg', 'LeftFoot', 'LeftAnkle'], ['RightUpperArm', 'RightLowerArm', 'RightElbow'], ['RightLowerArm', 'RightHand', 'RightWrist']]) {
    const a = `${j}RigAttachment`;
    near(b.partOriginsStuds[c], b.partOriginsStuds[p].map((v, i) => v + b.scaledAttachmentsStuds[p][a][i] - b.scaledAttachmentsStuds[c][a][i]), j);
  }
});

test('dwarf hero: skin check is not empty, both shoulders are covered, joint balls are contained or named', () => {
  const rows = Object.values(dwarf.qa.skinVisibleInShoulderZone.perInstance).flat();
  for (const p of ['LeftUpperArm', 'RightUpperArm']) assert.ok(rows.some(r => r.part === p && r.checkedFaces > 50), p);
  for (const r of rows) assert.equal(r.visibleFaces, 0, r.part);
  const joints = s => [...new Set(s.qa.jointBalls.map(r => `${r.module.split('.')[1]} ${r.attachment}`))].sort(); // the orc has three heads (scars)
  assert.equal(joints(dwarf).length, 26);
  assert.deepEqual(joints(dwarf), joints(spec));
  for (const r of dwarf.qa.jointBalls.filter(x => x.outside)) assert.match(r.attachment, /Wrist/);
  const cap = new Map(dwarf.qa.crossQa.allowed.map(a => [a.styles.join('|'), a.capPerModulePair]));
  for (const o of dwarf.qa.crossQa.overlaps) assert.ok(o.triangles <= cap.get(o.styles.join('|')), JSON.stringify(o));
  assert.equal(dwarf.qa.kitQa.visibility.lowerLayerSeen, 0);
  assert.ok(dwarf.qa.relaxedVisibility.every(r => r.reason && r.minVisibleFraction < r.kitDefault));
});

test('dwarf hero: slots cover helm, beard, plate, pauldrons, belt and boots; shins and footwear are swappable', () => {
  const by = Object.fromEntries(dwarf.kit.slots.map(s => [s.slot, s]));
  for (const s of ['headgear', 'beard', 'torso', 'legs', 'footwear']) assert.ok(by[s], s);
  // the former collar, chest, shoulder, forearm, skirt, tasset and belt slots are one coupled outfit, the default
  assert.deepEqual(by.torso.options[0].styles, ['dwarf_gorget', 'hero_plate', 'dwarf_pauldrons', 'dwarf_bracers', 'dwarf_kilt', 'dwarf_tassets', 'dwarf_belt']);
  assert.deepEqual([by.headgear.default, by.beard.default, by.torso.default], ['dwarf_helm', 'dwarf_beard', 'thane']);
  assert.deepEqual(dwarf.kit.slots.filter(s => s.open).map(s => [s.slot, s.options.length]),
    [['headgear', 4], ['face', 4], ['beard', 3], ['torso', 4], ['shins', 3], ['footwear', 3]]);
  assert.equal(dwarf.kit.combinations, 4 * 4 * 3 * 4 * 3 * 3);
  const q = dwarf.qa.kitQa, legs = q.combinations.filter(c => c.group === 'legs');
  assert.equal(new Set(legs.map(c => `${c.picks.shins}|${c.picks.footwear}`)).size, 9);
  assert.deepEqual(q.coverage.byGroup, {legs: 9, head: 48, torso: 4, cross: q.combinations.length - 61});
  assert.ok(adaptSpec('characters-hero-dwarf-v1', dwarf)['characters-hero-dwarf-v1'].tags.includes('hero'));
  assert.ok(buildCatalog().some(r => r.id === 'characters-hero-dwarf-v1'));
});

// --------------------------------------------------------------------------- male elf hero (own spec, own process)
const elf = JSON.parse(text('assets/specs/characters-hero-elf-m-v1.json'));
const er = elf.recipes[0];
const skullTop = (s, bt) => {
  const b = s.bodyTypes[bt];
  const sole = b.partOriginsStuds.LeftFoot[1] + b.scaledMeshCentreInReferencePartStuds.LeftFoot[1] - b.scaledSizesStuds.LeftFoot[1] / 2;
  return b.partOriginsStuds.Head[1] + 0.591 * b.scalesByPart.Head[1] - sole;
};

test('elf hero: the first male preset plus eight kit presets, one-handed leaf blade that exists as hands = 1, strict QA within budgets', () => {
  assert.deepEqual(elf.recipes.map(r => r.id), ['hero_elf_m_v1', 'elf_m_dawnblade_v1', 'elf_m_frostwarden_v1', 'elf_m_pathfinder_v1',
    'elf_m_foxrunner_v1', 'elf_m_starseer_v1', 'elf_m_sunscribe_v1', 'elf_m_swanguard_v1', 'elf_m_duskguard_v1']);
  assert.equal(elf.race, 'Elf');
  assert.equal(er.role, 'hero');
  assert.equal(er.weaponClass, 'sword');
  assert.equal(er.weaponId, 'SwordElfLeafBlade');
  assert.match(weaponDefs, /id = "SwordElfLeafBlade",[^}]*?hands = 1,/);
  assert.equal(er.twoHanded, false);
  assert.equal(er.weaponInModel, false);
  assert.equal(elf.qa.strict, true);
  assert.deepEqual(elf.qa.moduleErrors, []);
  assert.deepEqual(elf.qa.unresolvedFailures, []);
  assert.deepEqual(elf.qa.crossQa.unused, []);
  assert.ok(Math.max(...elf.recipes.map(r => r.triangles), elf.qa.kitQa.triangleMaximum.maximum, ...elf.qa.kitQa.combinations.map(c => c.triangles)) <= 30000);
  for (const m of elf.modules) {
    const cap = m.r15Part === 'Head' && m.kind === 'body' ? 3000 : {body: 2000, shell: 1500, accessory: 4000}[m.kind];
    assert.ok(m.triangles <= cap, `${m.id}: ${m.triangles}`);
  }
});

test('elf hero: right hand grips, left hand is open; orc and dwarf keep one mirrored grip', () => {
  assert.deepEqual(elf.qa.handQa.pose, {Right: 'grip', Left: 'open'});
  assert.deepEqual(elf.qa.handQa.errors, []);
  assert.deepEqual([er.bodyStyles.RightHand, er.bodyStyles.LeftHand], ['hero_grip', 'hero_open']);
  assert.equal(er.hands.left, 'mirrored_x of the hand_geo open pose');
  for (const s of ['Left', 'Right']) assert.equal(elf.bodyTypes.hero_elf_m.scalesByPart[`${s}Hand`].join(), '1,1,1');
  for (const pose of ['grip', 'open']) assert.equal(elf.qa.handQa.ownWristBall[pose].outside, 0, pose);
  const size = p => elf.heroBody.parts[p].sizeStuds.join();
  assert.notEqual(size('LeftHand'), size('RightHand'));
  assert.deepEqual(elf.qa.acceptedFindings.map(f => f.id).sort(), ['elf-hand-wrist-ball-left', 'elf-hand-wrist-ball-right']);
  for (const f of elf.qa.acceptedFindings) assert.ok(f.outside > 0 && f.outside <= f.maxOutside && f.outside > f.maxOutside - 3, f.id);
  for (const s of [spec, dwarf]) {
    assert.equal(s.qa.handQa.pose, 'grip');
    assert.equal(s.recipes[0].hands.left, 'mirrored_x of the right hand');
    assert.equal(s.recipes[0].bodyStyles.LeftHand, 'hero_grip');
  }
});

test('elf hero: about 5.8 studs, taller and slimmer than orc and dwarf', () => {
  const h = skullTop(elf, 'hero_elf_m');
  assert.ok(Math.abs(h - 5.8) < 0.05, `skull top ${h}`);
  assert.ok(h > skullTop(spec, 'hero_orc'));
  for (const p of ['UpperTorso', 'LeftUpperArm', 'LeftUpperLeg']) {
    for (const [s, bt] of [[spec, 'hero_orc'], [dwarf, 'hero_dwarf']]) {
      assert.ok(elf.bodyTypes.hero_elf_m.scaledSizesStuds[p][0] < s.bodyTypes[bt].scaledSizesStuds[p][0], `${p} ${bt}`);
    }
  }
  const b = elf.bodyTypes.hero_elf_m;
  for (const [p, c, j] of [['LowerTorso', 'UpperTorso', 'Waist'], ['UpperTorso', 'Head', 'Neck'], ['LeftUpperLeg', 'LeftLowerLeg', 'LeftKnee'],
    ['LeftLowerLeg', 'LeftFoot', 'LeftAnkle'], ['RightUpperArm', 'RightLowerArm', 'RightElbow'], ['LeftLowerArm', 'LeftHand', 'LeftWrist']]) {
    const a = `${j}RigAttachment`;
    near(b.partOriginsStuds[c], b.partOriginsStuds[p].map((v, i) => v + b.scaledAttachmentsStuds[p][a][i] - b.scaledAttachmentsStuds[c][a][i]), j);
  }
});

test('elf hero: leg and arm lengths are those of a tall human, unlike the first draft', () => {
  const b = elf.bodyTypes.hero_elf_m;
  const low = p => b.partOriginsStuds[p][1] + b.scaledMeshCentreInReferencePartStuds[p][1] - b.scaledSizesStuds[p][1] / 2;
  const sole = low('LeftFoot');
  const joint = (p, j) => b.partOriginsStuds[p][1] + b.scaledAttachmentsStuds[p][`${j}RigAttachment`][1] - sole;
  const within = (v, lo, hi, what) => assert.ok(v >= lo && v <= hi, `${what} ${v}`);
  const h = skullTop(elf, 'hero_elf_m');
  for (const s of ['Left', 'Right']) {
    const hip = joint(`${s}UpperLeg`, `${s}Hip`), knee = joint(`${s}LowerLeg`, `${s}Knee`);
    const shoulder = joint(`${s}UpperArm`, `${s}Shoulder`), elbow = joint(`${s}LowerArm`, `${s}Elbow`), wrist = joint(`${s}Hand`, `${s}Wrist`);
    within(hip / h, 0.50, 0.53, 'hip height / body height');
    within(knee / h, 0.27, 0.30, 'knee height / body height');
    within(shoulder, 4.52, 4.62, 'shoulder joint');
    within((shoulder - wrist) / hip, 0.56, 0.63, 'arm without hand / leg');
    within((elbow - wrist) / (shoulder - elbow), 0.74, 0.86, 'forearm / upper arm');
  }
  const tips = low('LeftHand') - sole; // the open hand
  within(tips, 1.95, 2.1, 'finger tips');
  assert.ok(tips > joint('LeftLowerLeg', 'LeftKnee') + 0.2, 'finger tips end above the knee');
});

test('elf hero: nothing of orc or dwarf carries over, arms and legs are cloth, joint balls are contained or named', () => {
  assert.deepEqual(Object.keys(elf.skinTones), ['elf_fair', 'elf_pale', 'elf_tan', 'elf_deep']);
  for (const r of elf.recipes) assert.ok(r.colours.materialsUsed.every(m => !m.startsWith('Orc_Body_') && !/OrcV_Skin(Dark)?_(?!elf_)/.test(m)));
  assert.ok(!elf.modules.some(m => /dwarf|hero_orc/.test(m.id)));
  assert.ok(!/dwarf|orc_|mantle/.test(JSON.stringify([elf.qa.crossQa.allowed, elf.qa.kitQa.pairs.allowed])));
  for (const m of elf.modules.filter(m => m.kind === 'body' && /(Arm|Leg)$/.test(m.r15Part))) {
    assert.deepEqual(m.materials, ['OrcV_Cloth_Dark'], `${m.id} is cloth, so no skin can show at the shoulder`);
  }
  const joints = s => [...new Set(s.qa.jointBalls.map(r => `${r.part} ${r.attachment}`))].sort(); // the orc has three heads (scars)
  assert.deepEqual(joints(elf), joints(spec));
  for (const r of elf.qa.jointBalls.filter(x => x.outside)) assert.match(r.attachment, /Wrist/);
});

test('elf hero: long hair touches no collar, back plate or pauldron, standing or bent; overlaps stay capped', () => {
  const c = elf.qa.crossQa;
  assert.deepEqual(c.poses, ['standing', 'bent']);
  assert.ok(elf.modules.some(m => m.style === 'elf_hair'));
  assert.ok(!c.overlaps.some(o => o.styles.includes('elf_hair')) && !c.allowed.some(a => a.styles.includes('elf_hair')));
  const touching = elf.qa.kitQa.pairs.overlaps.filter(o => o.styles.includes('elf_hair')); // every head with every outfit
  assert.ok(touching.length > 0 && touching.every(o => o.styles.includes('elf_circlet')), 'long hair only touches its circlet');
  const cap = new Map(c.allowed.map(a => [a.styles.join('|'), a.capPerModulePair]));
  for (const o of c.overlaps) assert.ok(o.triangles <= cap.get(o.styles.join('|')), JSON.stringify(o));
  assert.ok(elf.qa.namedExemptions.every(e => ['elf_circlet|elf_hair', 'elf_hood|elf_hood_hair'].includes(`${e.garment}|${e.lower}`) && e.reason));
  for (const x of elf.recipes) for (const v of Object.values(elf.qa.layerQa[x.id].verified)) assert.ok(v.verified > 0);
  assert.ok(elf.qa.notChecked.length >= 2, 'gaps are listed');
});

test('elf hero: slots, swappable shins and footwear, catalogue entry', () => {
  const by = Object.fromEntries(elf.kit.slots.map(s => [s.slot, s]));
  for (const s of ['head', 'torso', 'shins', 'footwear']) assert.ok(by[s], s);
  assert.deepEqual(elf.kit.slots.filter(s => s.open).map(s => s.slot), ['head', 'torso', 'shins', 'footwear']);
  assert.equal(elf.kit.combinations, 80);
  assert.deepEqual(elf.qa.kitQa.coverage.byGroup, {legs: 4, head: 4, torso: 5, cross: elf.qa.kitQa.combinations.length - 13});
  assert.equal(elf.qa.kitQa.visibility.lowerLayerSeen, 0);
  assert.ok(elf.qa.kitQa.modules.every(m => m.bulkStuds <= m.bulkCapStuds && (m.innerSurfaceMaxOffBodyStuds ?? m.deepestVertexOffBodyStuds) <= 0));
  assert.ok(buildCatalog().some(r => r.id === 'characters-hero-elf-m-v1' && r.tags.includes('hero')));
});

// --------------------------------------------------------------------------- female elf hero (own spec, own process)
const elfF = JSON.parse(text('assets/specs/characters-hero-elf-f-v1.json'));
const fr = elfF.recipes[0];
const target = (s, name) => s.heroBody.targets.find(t => t.target === name).got;

test('female elf hero: the first female preset plus eight kit presets, leaf blade, strict QA within budgets, own caps', () => {
  assert.deepEqual(elfF.recipes.map(r => r.id), ['hero_elf_f_v1', 'elf_f_moonblade_v1', 'elf_f_rosethorn_v1', 'elf_f_wildwalker_v1',
    'elf_f_sparrowhawk_v1', 'elf_f_tidecaller_v1', 'elf_f_embersage_v1', 'elf_f_doveguard_v1', 'elf_f_ivyguard_v1']);
  assert.equal(elfF.race, 'Elf');
  assert.match(elfF.description, /female elf heroes \(hero_elf_f_v1 plus eight kit presets\)/);
  assert.match(elfF.generator, /--race elf_f /);
  assert.equal(fr.role, 'hero');
  assert.equal(fr.weaponId, 'SwordElfLeafBlade');
  assert.equal(fr.twoHanded, false);
  assert.equal(elfF.qa.strict, true);
  assert.deepEqual(elfF.qa.moduleErrors, []);
  assert.deepEqual(elfF.qa.unresolvedFailures, []);
  assert.deepEqual(elfF.qa.crossQa.unused, []);
  assert.ok(Math.max(...elfF.recipes.map(r => r.triangles), elfF.qa.kitQa.triangleMaximum.maximum, ...elfF.qa.kitQa.combinations.map(c => c.triangles)) <= 30000);
  for (const m of elfF.modules) {
    const cap = m.r15Part === 'Head' && m.kind === 'body' ? 3000 : {body: 2000, shell: 1500, accessory: 4000}[m.kind];
    assert.ok(m.triangles <= cap, `${m.id}: ${m.triangles}`);
  }
  // every cap is the largest overlap measured on the female build itself, not a number copied from the male
  const c = elfF.qa.crossQa;
  for (const a of c.allowed) {
    const worst = Math.max(...c.overlaps.filter(o => o.styles.join('|') === a.styles.join('|')).map(o => o.triangles));
    assert.equal(a.capPerModulePair, worst, a.styles.join('|'));
  }
  for (const o of c.overlaps) assert.ok(c.allowed.some(a => a.styles.join('|') === o.styles.join('|')), JSON.stringify(o));
});

test('female elf hero: about 5.5 studs, narrower shoulders than the male, waist narrower than the hips', () => {
  const h = skullTop(elfF, 'hero_elf_f');
  assert.ok(Math.abs(h - 5.5) < 0.05, `skull top ${h}`);
  assert.ok(h < skullTop(elf, 'hero_elf_m'));
  const f = elfF.bodyTypes.hero_elf_f, m = elf.bodyTypes.hero_elf_m;
  const shoulder = b => Math.abs(b.partOriginsStuds.LeftUpperArm[0] + b.scaledAttachmentsStuds.LeftUpperArm.LeftShoulderRigAttachment[0]);
  assert.ok(shoulder(f) < shoulder(m) - 0.05, `${shoulder(f)} ${shoulder(m)}`);
  assert.ok(f.scaledSizesStuds.UpperTorso[0] < m.scaledSizesStuds.UpperTorso[0]);
  assert.ok(target(elfF, 'waist')[0] < 0.8 * target(elfF, 'hips')[0]);
  assert.ok(target(elfF, 'waist')[0] < target(elf, 'waist')[0]);
  for (const [p, c, j] of [['LowerTorso', 'UpperTorso', 'Waist'], ['UpperTorso', 'Head', 'Neck'], ['LeftUpperLeg', 'LeftLowerLeg', 'LeftKnee'],
    ['LeftLowerLeg', 'LeftFoot', 'LeftAnkle'], ['RightUpperArm', 'RightLowerArm', 'RightElbow'], ['LeftLowerArm', 'LeftHand', 'LeftWrist']]) {
    const a = `${j}RigAttachment`;
    near(f.partOriginsStuds[c], f.partOriginsStuds[p].map((v, i) => v + f.scaledAttachmentsStuds[p][a][i] - f.scaledAttachmentsStuds[c][a][i]), j);
  }
});

test('female elf hero: chest and waist are covered, torso skin starts at the neck base', () => {
  const c = elfF.qa.chestCoverage;
  assert.equal(c.lowestSkinY.LowerTorso, null);
  assert.ok(c.lowestSkinY.UpperTorso > c.cuirassTopY && c.lowestSkinY.UpperTorso > c.shoulderPivotY + 0.2);
  assert.ok(c.gorgetLowerEdgeY.front < c.lowestSkinY.UpperTorso && c.gorgetLowerEdgeY.back < c.lowestSkinY.UpperTorso);
  for (const m of elfF.modules.filter(m => m.kind === 'body' && /(Arm|Leg|LowerTorso)$/.test(m.r15Part))) {
    assert.deepEqual(m.materials, ['OrcV_Cloth_Dark'], m.id);
  }
  for (const s of ['elf_cuirass', 'elf_gorget', 'elf_skirt']) {
    assert.ok(fr.moduleIds.some(id => id.startsWith(`${s}.`)), s);
    const poke = elfF.qa.pokeCheck.hero_elf_f_v1.filter(r => r.module.startsWith(`${s}.`));
    assert.ok(poke.length > 0 && poke.every(r => r.poking === 0), s);
  }
});

test('female elf hero: right hand grips, left hand is open, slimmer than the male hands', () => {
  assert.deepEqual(elfF.qa.handQa.pose, {Right: 'grip', Left: 'open'});
  assert.deepEqual(elfF.qa.handQa.errors, []);
  assert.deepEqual([fr.bodyStyles.RightHand, fr.bodyStyles.LeftHand], ['hero_grip', 'hero_open']);
  for (const pose of ['grip', 'open']) assert.equal(elfF.qa.handQa.ownWristBall[pose].outside, 0, pose);
  for (const s of ['Left', 'Right']) {
    assert.equal(elfF.bodyTypes.hero_elf_f.scalesByPart[`${s}Hand`].join(), '1,1,1');
    assert.ok(elfF.heroBody.parts[`${s}Hand`].sizeStuds[2] < elf.heroBody.parts[`${s}Hand`].sizeStuds[2], s);
  }
  for (const f of elfF.qa.acceptedFindings) assert.ok(/^elf-hand-wrist-ball-/.test(f.id) && f.outside === f.maxOutside, f.id);
  for (const r of elfF.qa.jointBalls.filter(x => x.outside)) assert.match(r.attachment, /Wrist/);
});

test('female elf hero: own hair touches no garment standing or bent, own head, catalogue entry', () => {
  const c = elfF.qa.crossQa;
  assert.deepEqual(c.poses, ['standing', 'bent']);
  assert.ok(elfF.modules.some(m => m.style === 'elf_hair_f') && !elfF.modules.some(m => m.style === 'elf_hair'));
  assert.ok(!c.overlaps.some(o => o.styles.includes('elf_hair_f')) && !c.allowed.some(a => a.styles.includes('elf_hair_f')));
  const touching = elfF.qa.kitQa.pairs.overlaps.filter(o => o.styles.includes('elf_hair_f')); // every head with every outfit
  assert.ok(touching.length > 0 && touching.every(o => o.styles.includes('elf_circlet')), 'long hair only touches its circlet');
  assert.equal(fr.bodyStyles.Head, 'elf_woman');
  assert.ok(fr.colours.materialsUsed.includes('ElfH_HairAuburn') && !er.colours.materialsUsed.includes('ElfH_HairAuburn'));
  assert.ok(elfF.qa.namedExemptions.every(e => ['elf_circlet|elf_hair_f', 'elf_hood|elf_hood_hair'].includes(`${e.garment}|${e.lower}`) && e.reason));
  assert.ok(buildCatalog().some(r => r.id === 'characters-hero-elf-f-v1' && r.tags.includes('hero') && r.tags.includes('female')));
});

test('forearm to hand transition: every race hero passes the wrist fit gate on both sides', () => {
  for (const id of ['race-heroes', 'hero-dwarf', 'hero-elf-m', 'hero-elf-f', 'hero-human-m', 'hero-human-f']) {
    const qa = JSON.parse(text(`assets/specs/characters-${id}-v1.json`)).qa;
    assert.deepEqual(qa.wristFit.sides.map(r => r.part), ['RightHand', 'LeftHand'], id);
    assert.ok(qa.moduleErrors.every(e => !e.startsWith('wrist fit')), id);
    for (const r of qa.wristFit.sides) {
      assert.ok(Math.min(...r.cover) >= 0.9, `${id} ${r.part}: width and depth at the arm end`);
      assert.ok(r.outsideStuds <= 0.004 && r.necks === 0, `${id} ${r.part}: no step, no neck`);
      assert.ok(r.bentOutsideStuds <= 0.02 && r.bentNotchRatio >= 0.8, `${id} ${r.part}: bent wrist`);
      assert.ok(r.rearLipStuds <= 0.015, `${id} ${r.part}: no ledge at the rear`);
      assert.ok(r.plusXStepStuds <= 0.0165, `${id} ${r.part}: no step in the back-of-hand outline`);
      assert.ok(r.flankRatio === undefined || r.flankRatio >= 0.6, `${id} ${r.part}: no hollow beside the handle`);
    }
  }
});
