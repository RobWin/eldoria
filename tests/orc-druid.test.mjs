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

test('druid beard: every strand is built, rooted in the head and clear of torso, collar and leaves', () => {
  const b = chr.qa.beardStrands;
  assert.deepEqual(b.expected, {lock: 12, braid: 3, bead: 6, tassel: 9});
  assert.deepEqual(b.counts, b.expected);
  assert.equal(b.strands.length, 30);
  assert.equal(new Set(b.strands.map(s => `${s.kind} ${s.name}`)).size, 30, 'strand names are unique');
  for (const s of b.strands) {
    const id = `${s.kind} ${s.name}`;
    assert.ok(s.attachPairs > 0, `${id} is detached`);
    assert.equal(s.attachedTo, ['lock', 'braid'].includes(s.kind) ? 'head' : 'braid', id);
    if (s.attachedTo === 'head') assert.ok(s.headPairs > 0, `${id} has no head contact`);
    assert.equal(s.torsoPairs, 0, `${id} cuts into the torso`);
    assert.equal(s.collarPairs + s.mantlePairs, 0, `${id} cuts into collar or mantle`);
  }
  assert.ok(!Object.keys(chr.qa.crossQa.measuredMaxPerStylePair).some(k => k.includes('druid_beard')), 'the beard overlaps no other part');
  for (const v of chr.qa.beadVisibility) assert.ok(v.fraction >= 0.6, v.pose);
});

test('druid braids: they lie on tunic, collar and leaves in standing and hold, limits not loosened', () => {
  const g = chr.qa.braidGap;
  assert.ok(g.maxGapStuds <= 0.09 && g.maxFreeSpanStuds <= 0.65, 'limits');
  assert.deepEqual(g.rows.map(r => `${r.pose} ${r.braid}`).sort(),
    ['hold', 'standing'].flatMap(p => ['middle', 'minusX', 'plusX'].map(b => `${p} ${b}`)));
  for (const r of g.rows) {
    assert.ok(r.maxGapStuds <= g.maxGapStuds, `${r.pose} ${r.braid} gap ${r.maxGapStuds}`);
    assert.ok(r.freeSpanStuds <= g.maxFreeSpanStuds, `${r.pose} ${r.braid} free span ${r.freeSpanStuds}`);
    assert.ok(r.ringsChecked >= 6, `${r.pose} ${r.braid}: too few rings checked`);
  }
});

test('druid wrap tabs and mantle leaves: every piece exists and its root cuts into its surface', () => {
  const s = chr.qa.seatedPieces;
  assert.deepEqual(s.expected, {'druid_wraps.LeftLowerArm': 7, 'druid_wraps.RightLowerArm': 7, 'druid_wraps.LeftLowerLeg': 7,
    'druid_wraps.RightLowerLeg': 7, 'druid_mantle.UpperTorso': 26});
  for (const [key, n] of Object.entries(s.expected)) {
    const names = s.pieces.filter(p => `${p.style}.${p.part}` === key).map(p => p.name);
    assert.equal(new Set(names).size, n, key);
    assert.equal(names.length, n, key);
  }
  for (const p of s.pieces) assert.ok(p.rootPairs > 0, `${p.kind} ${p.name} of ${p.style} ${p.part} floats`);
});

test('druid braid and seat checks feed the errors that stop the build', () => {
  const src = fs.readFileSync(new URL('../tools/gen/characters/orc_druid.py', import.meta.url), 'utf8');
  const stop = src.indexOf('if errors and not args.report_only:');
  for (const [fn, err] of [['druid_braid_gap_qa', 'gap_err'], ['druid_seat_qa', 'seat_err']]) {
    const call = src.search(new RegExp(`${err} = ${fn}\\(inst\\)\\s+errors \\+= ${err}`));
    assert.ok(call > 0 && call < stop, fn);
  }
});

test('druid caps: only belt+skin is raised against the caps before the refit, by one pair', () => {
  const raised = chr.qa.crossQa.allowed.filter(a => a.previousCap !== undefined && a.cap > a.previousCap);
  assert.deepEqual(raised.map(a => a.styles.join('+')).sort(), ['druid_belt+skin']);
  for (const a of raised) assert.ok(a.cap - a.previousCap <= 1, a.styles.join('+'));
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

test('druid scars: --scar option, guards for non-default variants, default grooves measured in the spec', () => {
  const src = fs.readFileSync(new URL('../tools/gen/characters/orc_druid.py', import.meta.url), 'utf8');
  assert.match(src, /SCAR_CHOICES = \("none", "cheek", "claw", "temple"\)/);
  const def = src.match(/DEFAULT_SCAR = "(\w+)"/)[1];
  assert.ok(['cheek', 'claw', 'temple'].includes(def), 'the default is a real scar');
  assert.match(src, /p\.add_argument\("--scar", choices=SCAR_CHOICES, default=DEFAULT_SCAR/);
  // grooves are cut into the head at runtime; none returns before the head builder is wrapped, and no raised strips are left
  assert.match(src, /def install_scar\(scar\):[\s\S]*?if scar == "none":\s+return\s/);
  assert.ok(!/druid_scar_|SLOT_RANK\["scar"\]/.test(src), 'raised scar strips are gone');
  // a non-default variant is a preview: write-caps refused, no overwrite guard, head renders in a subdirectory, return before the blend and the spec
  assert.match(src, /variant_run = args\.scar != DEFAULT_SCAR/);
  assert.match(src, /if variant_run and args\.write_caps:\s+raise SystemExit/);
  assert.match(src, /not args\.report_only and not variant_run:/);
  const run = src.indexOf('if variant_run:  # preview only');
  assert.ok(run > 0 && run < src.indexOf('druid_blend.save_clean(out)') && run < src.indexOf('spec = build_spec('), 'variant run returns before save and spec');
  assert.match(src, /f"scar-\{args\.scar\}"/);
  // the committed spec carries exactly the default scar and no other variant
  const r = chr.recipes.find(x => x.id === 'orc_druid_v1');
  assert.equal(r.scar, def);
  assert.ok(!chr.modules.some(m => /scar/i.test(m.slot) || /druid_scar_/.test(m.id)), 'no separate scar module');
  const q = chr.qa.scarQa;
  assert.equal(q.variant, def);
  assert.equal(q.grooves.length, def === 'claw' ? 3 : 1);
  for (const g of q.grooves) { // measured on the built head against the uncut skull
    assert.ok(g.measuredMaxDepthStuds >= 0.02 && g.measuredMaxDepthStuds <= 0.035, `depth ${g.measuredMaxDepthStuds}`);
    assert.ok(g.measuredMouthStuds >= 0.04 && g.measuredMouthStuds <= 0.055, `mouth ${g.measuredMouthStuds}`);
    assert.ok(g.floorVertices >= 3);
  }
  if (q.grooves.length > 1) assert.ok(q.minSkinRidgeStuds >= 0.025, 'skin ridge between the grooves');
  const head = chr.modules.find(m => m.kind === 'body' && m.r15Part === 'Head');
  assert.ok(head.materials.includes('OrcV_Scar') && head.materials.length <= 6);
  assert.deepEqual(chr.modules.filter(m => m.materials.includes('OrcV_Scar')).map(m => m.id), [head.id]);
  assert.ok(q.addedHeadTriangles > 0 && q.addedHeadTriangles <= 80 && head.triangles <= 2000);
  assert.ok(chr.qa.triangleTotals.orc_druid_v1 <= 30000);
});
