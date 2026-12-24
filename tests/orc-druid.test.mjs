import assert from 'node:assert/strict';
import test from 'node:test';
import fs from 'node:fs';
import {adaptSpec, buildCatalog} from '../tools/model-catalog.mjs';

const json = file => JSON.parse(fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8'));
const chr = json('assets/specs/characters-orc-druid-v1.json');
const staff = json('assets/specs/eldoria-weapon-staff-orc-druid-v1.json');

test('druid character: strict QA, budgets, hands, poses', () => {
  assert.equal(chr.id, 'characters-orc-druid-v1');
  assert.equal(chr.category, 'character-variants');
  assert.equal(chr.race, 'Orc');
  assert.equal(chr.qa.strict, true);
  assert.deepEqual(chr.qa.moduleErrors, []);
  assert.ok(chr.qa.triangleTotals.orc_druid_v1 <= 30000);
  const r = chr.recipes.find(x => x.id === 'orc_druid_v1');
  assert.equal(r.bodyStyles.RightHand, 'druid_grip');
  assert.equal(r.bodyStyles.LeftHand, 'druid_open');
  assert.equal(r.weaponInModel, false);
  assert.equal(r.arsenalId, 'O15');
  assert.deepEqual(chr.qa.posesChecked, ['standing', 'bent', 'hold', 'cast']);
  for (const a of chr.qa.acceptedFindings) assert.ok(a.outside <= a.maxOutside && a.reason, a.id);
  for (const a of chr.qa.crossQa.allowed) assert.ok(a.cap > 0 && a.reason, a.styles.join('+'));
  for (const [pair, n] of Object.entries(chr.qa.crossQa.measuredMaxPerStylePair)) {
    const row = chr.qa.crossQa.allowed.find(a => a.styles.join('+') === pair);
    assert.ok(row && n <= row.cap, `${pair} ${n}`);
  }
});

test('druid character: staff clearance in hold and cast, same-style caps, shell and part limits, specific reasons', () => {
  const x = chr.qa.crossQa;
  assert.ok(x.poses.includes('hold') && x.poses.includes('cast'));
  // the staff mesh is live (touches the excluded gripping hand) in both poses, and every other staff overlap is capped
  for (const pose of ['hold', 'cast']) assert.ok(x.staffRightHandProbe[pose] > 0, 'staff mesh not live in ' + pose);
  for (const row of x.staff) {
    const cap = x.allowed.find(a => a.styles.join('+') === row.pair);
    assert.ok(cap && row.triangles <= cap.cap, 'staff overlap not capped: ' + row.pair + ' ' + row.pose);
    assert.ok(row.parts.includes('staff') && !row.parts.includes('RightHand'));
  }
  assert.equal(x.skippedSameStyle, undefined, 'same-style overlaps are capped now, not skipped');
  const single = Object.keys(x.measuredMaxPerStylePair).filter(k => !k.includes('+'));
  assert.ok(single.length > 0, 'same-style overlaps are measured');
  for (const k of single) {
    const row = x.allowed.find(a => a.styles.join('+') === k);
    assert.ok(row && x.measuredMaxPerStylePair[k] <= row.cap, 'same-style cap ' + k);
  }
  for (const a of x.allowed) {
    assert.ok(a.reason.length >= 40 && !/^measured in /.test(a.reason) && !/TODO/.test(a.reason), a.styles.join('+'));
    if (a.previousCap !== undefined && a.cap > a.previousCap) assert.match(a.reason, /raised/i, a.styles.join('+'));
  }
  for (const m of chr.modules) {
    if (m.kind === 'body') assert.ok(m.triangles <= 2000, 'body part ' + m.id + ' ' + m.triangles);
    else assert.ok(m.triangles <= 1500, 'shell ' + m.id + ' ' + m.triangles);
  }
  assert.ok(chr.qa.unchecked.every(u => !/staff penetration of robe and body is measured by staffQa/.test(u)), 'stale staff note');
  const caps = json('tools/gen/characters/orc_druid_caps.json');
  for (const r of caps.layer) {
    assert.ok(r.reason.length >= 40 && !/^measured poke of rigid pieces/.test(r.reason), r.example);
    if (r.previousCap !== undefined && r.cap > r.previousCap) assert.match(r.reason, /raised/i, r.example);
  }
  assert.ok(chr.qa.triangleTotals.orc_druid_v1 <= 30000);
  assert.equal(chr.modules.reduce((n, m) => n + m.triangles, 0), chr.qa.triangleTotals.orc_druid_v1);
});

test('druid staff: arsenal O15, length, grip radius, documented triangle exception', () => {
  assert.equal(staff.arsenalId, 'O15');
  assert.ok(Math.abs(staff.lengthStuds - 5.5) < 0.05);
  assert.ok(staff.triangles <= staff.maxTriangles && staff.maxTriangles <= 5000);
  assert.ok(staff.triangles > 4000, 'sanity: exceeds the accessory limit, so the note must exist');
  assert.match(staff.triangleBudgetNote, /3000/);
  assert.ok(staff.grip.maxRadiusFromHandleAxisStuds < 0.108);
  assert.ok(chr.qa.staffQa.gripRadiusStuds < chr.qa.staffQa.gripLimitStuds);
  const [lo, hi] = chr.qa.staffQa.handSpanAlongAxisStuds;
  assert.ok(lo >= -chr.qa.staffQa.gripZoneHalfStuds && hi <= chr.qa.staffQa.gripZoneHalfStuds + 1e-3);
});

test('catalog: both specs adapt, planned O15 row is replaced by the built staff', () => {
  assert.ok(adaptSpec('characters-orc-druid-v1', chr));
  assert.ok(adaptSpec('eldoria-weapon-staff-orc-druid-v1', staff));
  const ids = buildCatalog().map(r => r.id);
  assert.ok(ids.includes('characters-orc-druid-v1'));
  assert.ok(ids.includes('eldoria-weapon-staff-orc-druid-v1'));
  assert.ok(!ids.includes('planned-weapon-o15'));
});

test('druid scars: --scar option, guards for non-default variants, default scar in the spec', () => {
  const src = fs.readFileSync(new URL('../tools/gen/characters/orc_druid.py', import.meta.url), 'utf8');
  assert.match(src, /SCAR_CHOICES = \("none", "cheek", "claw", "temple"\)/);
  const def = src.match(/DEFAULT_SCAR = "(\w+)"/)[1];
  assert.ok(['cheek', 'claw', 'temple'].includes(def), 'the default is a real scar');
  assert.match(src, /p\.add_argument\("--scar", choices=SCAR_CHOICES, default=DEFAULT_SCAR/);
  // druid-local scar slot above facemark, accessory kind (registered directly, not through the shell-only S())
  assert.match(src, /ov\.SLOT_RANK\["scar"\] = 1\.1/);
  assert.match(src, /ov\.style\(f"druid_scar_\{name\}", "injury", "accessory"/);
  // a non-default variant is a preview: write-caps refused, no overwrite guard, head renders in a subdirectory, return before the blend and the spec
  assert.match(src, /variant_run = args\.scar != DEFAULT_SCAR/);
  assert.match(src, /if variant_run and args\.write_caps:\s+raise SystemExit/);
  assert.match(src, /not args\.report_only and not variant_run:/);
  const run = src.indexOf('if variant_run:  # preview only');
  assert.ok(run > 0 && run < src.indexOf('druid_blend.save_clean(out)') && run < src.indexOf('spec = build_spec('), 'variant run returns before save and spec');
  assert.match(src, /f"scar-\{args\.scar\}"/);
  // the committed spec carries exactly the default scar and no other variant
  const r = chr.recipes.find(x => x.id === 'orc_druid_v1');
  assert.deepEqual(r.recipeModules.filter(m => m.startsWith('druid_scar_')), [`druid_scar_${def}`]);
  const scar = chr.modules.filter(m => m.style === `druid_scar_${def}`);
  assert.equal(scar.length, 1);
  assert.equal(scar[0].kind, 'accessory');
  assert.ok(!chr.modules.some(m => m.style && m.style.startsWith('druid_scar_') && m.style !== `druid_scar_${def}`));
  assert.ok(chr.qa.triangleTotals.orc_druid_v1 <= 30000);
});
