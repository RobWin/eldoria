import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import {ARMOUR_SLOTS, load, picksOf, select, signature} from '../tools/human-compose.mjs';

const text = file => fs.readFileSync(new URL(`../${file}`, import.meta.url), 'utf8');
const data = load();
const file = JSON.parse(text('assets/characters/human-presets.json'));

const weapons = new Map([...text('src/shared/Eldoria/WeaponDefs.luau').matchAll(/\bid = "(\w+)",[^{}]*?\bweaponType = "(\w+)"/g)].map(m => [m[1], m[2]]));
const stats = text('src/server/EnemyStats.luau');
const keys = table => {
  const body = stats.match(new RegExp(`^EnemyStats\\.${table} = \\{$([\\s\\S]*?)^\\}`, 'm'))[1];
  return new Set([...body.matchAll(/^\t(\w+) = /gm)].map(m => m[1]));
};
const RANKS = keys('Ranks'), ROLES = keys('Roles');

// Snapshot of the human presets of assets/characters/kit-presets.json of the character-kit runtime, commit cc4684d7
// (not on this branch).
const RUNTIME = [
  {"id":"human-hero","role":"commoner","picks":["body.reference","skin.tan","hairColour.brown","face.plain","hair.swept","beard.boxed","top.shirt","sleeves.shirt-short","legwear.trousers","outer.vest","footwear.boots","belt.leather"]},
  {"id":"human-commoner-woman","role":"commoner","picks":["body.female","skin.tan","hairColour.red","face.plain","hair.long","top.tunic","legwear.trousers","footwear.shoes","belt.leather"],"colours":{"legwear":"SlateDark"}},
  {"id":"human-commoner-short","role":"commoner","picks":["body.short","skin.tan","hairColour.blond","face.plain","hair.crop","beard.moustache","top.tunic","sleeves.tunic-short","legwear.trousers","footwear.boots","belt.leather"],"colours":{"top":"Slate","legwear":"Wine"}},
  {"id":"human-commoner-stout","role":"commoner","picks":["body.heavy-man","skin.tan","hairColour.grey","face.plain","hair.curly","beard.goatee","top.tunic","sleeves.tunic-short","legwear.trousers","footwear.shoes","belt.leather"],"colours":{"top":"Ochre","legwear":"SlateDark"}},
  {"id":"human-commoner-peg","role":"commoner","picks":["body.strong","skin.tan","hairColour.grey","face.plain","injury.peg-leg","hair.crop","beard.long","top.shirt","sleeves.shirt-one-long","legwear.trousers","footwear.shoes","belt.rope","pouch.left"],"colours":{"top":"Slate","legwear":"Wine"}},
  {"id":"human-commoner-long-hair","role":"commoner","picks":["body.reference","skin.tan","hairColour.white","face.stubble","hair.shoulder","beard.goatee","top.shirt","sleeves.shirt-one-long","legwear.trousers","footwear.boots","belt.leather","pouch.right"],"colours":{"top":"Rust","legwear":"SlateDark"}},
  {"id":"human-thug-hook","role":"bandit-thug","picks":["body.reference","skin.tan","hairColour.white","face.plain","injury.hook-hand","hair.curly","top.shirt","legwear.trousers","outer.vest","arms.wraps","footwear.boots","belt.rope"],"colours":{"top":"Bone","legwear":"Jerkin","outer":"Moss"}},
  {"id":"human-thug-bearded","role":"bandit-thug","picks":["body.reference","skin.tan","hairColour.red","face.stubble","hair.Hair_Messy","beard.boxed","top.tunic","legwear.trousers","footwear.shoes","belt.rope","pouch.right"],"colours":{"top":"Plum","legwear":"Soot"}},
  {"id":"human-thug-fat","role":"bandit-thug","picks":["body.fat","skin.tan","hairColour.black","face.stubble","hair.buzz","beard.moustache","top.tunic","legwear.trousers","arms.wrap-right","footwear.shoes","belt.rope"],"colours":{"top":"Linen","legwear":"MossDark"}},
  {"id":"human-thug-woman","role":"bandit-thug","picks":["body.female","skin.tan","hairColour.brown","face.plain","hair.crown-braid","top.tunic","legwear.trousers","arms.armband","footwear.wraps","belt.leather","pouch.both"],"colours":{"top":"Plum"}},
  {"id":"human-lurker-hood","role":"bandit-lurker","picks":["body.reference","skin.tan","hairColour.brown","face.missing-tooth","injury.missing-tooth","beard.moustache","top.shirt","sleeves.shirt-short","legwear.trousers","outer.vest","arms.wraps","hat.hood","footwear.wraps","belt.rope","pouch.both"],"colours":{"top":"Linen","legwear":"Jerkin","outer":"Moss","hat":"Wine"}},
  {"id":"human-lurker-scar","role":"bandit-lurker","picks":["body.lean","skin.tan","hairColour.red","face.scar","injury.scar","top.shirt","sleeves.shirt-one-long","legwear.trousers","hat.hood","mask.face-mask","footwear.shoes","belt.rope"],"colours":{"top":"Slate","legwear":"Jerkin","hat":"Soot","mask":"Wine"}},
  {"id":"human-captain-scarf","role":"bandit-captain","picks":["body.lean","skin.tan","hairColour.brown","face.plain","hair.under-crop","top.shirt","sleeves.shirt-short","legwear.trousers","outer.vest","arms.armband","hat.headscarf","mask.face-mask","footwear.boots","belt.rope","pouch.left"],"colours":{"top":"Slate","legwear":"Jerkin","outer":"Ochre","hat":"Ochre"}},
  {"id":"human-captain-coat","role":"bandit-captain","picks":["body.short","skin.tan","hairColour.blond","face.plain","hair.under-crop","beard.boxed","top.shirt","legwear.trousers","outer.coat","hat.floppy","footwear.boots","belt.leather"],"colours":{"top":"Slate","outer":"Mud","hat":"Jerkin"}},
];

const compose = p => select({picks: p.picks, colours: p.colours, id: p.id}, data);
const isBandit = p => p.faction === 'bandit' || p.role.startsWith('bandit-');

// What an onlooker compares, area by area, on the composed person. Belt, pouch and arms are too small to count.
function areas(person) {
  const {slots} = person, {colours} = picksOf(person, data);
  const dyed = slot => `${slots[slot]} ${colours[slot] ?? ''}`;
  return {
    body: person.family,
    hair: slots.hair === 'none' ? 'none' : `${slots.hair} ${person.hairColour}`,
    beard: slots.beard,
    headwear: `${dyed('hat')} ${slots.headgear ?? ''}`,
    mask: dyed('mask'),
    top: dyed('top'),
    sleeves: slots.sleeves,
    outer: dyed('outer'),
    legwear: dyed('legwear'),
    footwear: slots.footwear,
    injury: slots.injury,
    ...Object.fromEntries(ARMOUR_SLOTS.filter(s => s !== 'headgear').map(s => [s, slots[s] ?? 'none'])),
  };
}
const LARGE = ['body', 'top', 'outer', 'legwear'];

// The areas in which two composed people visibly differ. A hider and what it hides count once.
function differences(a, b) {
  const x = areas(a), y = areas(b), {manifest} = data;
  const found = new Set(Object.keys(x).filter(area => x[area] !== y[area]));
  const either = test => test(a.slots) || test(b.slots);
  if (found.has('headwear')) {
    if (either(s => manifest.hat[s.hat].hidesHair || manifest.headgear[s.headgear]?.hidesHair)) found.delete('hair');
    // An open hat reshapes the hair under it: only a colour seen on both still tells them apart.
    else if (either(s => manifest.hat[s.hat].underHat) && (x.hair === 'none' || y.hair === 'none' || a.hairColour === b.hairColour)) found.delete('hair');
    if (either(s => manifest.headgear[s.headgear]?.hidesBeard)) found.delete('beard');
  }
  if (found.has('mask') && either(s => manifest.mask[s.mask].hidesBeard)) found.delete('beard');
  if (found.has('outer') && either(s => manifest.outer[s.outer].replacesSleeves)) found.delete('sleeves');
  return [...found];
}

// Why two presets are too alike, or nothing: three areas, and next to a bandit one of them a large one.
function tooAlike(p, q) {
  const found = differences(compose(p), compose(q));
  if (found.length < 3) return `${p.id} ~ ${q.id}: differ only in ${found.join(', ') || 'nothing'}`;
  if ((isBandit(p) || isBandit(q)) && !found.some(area => LARGE.includes(area))) return `${p.id} ~ ${q.id}: no large area among ${found.join(', ')}`;
}

// Every pair with one of our presets; runtime pairs are not ours to judge.
const alikePairs = presets => presets.flatMap((p, i) => [...presets.slice(i + 1), ...RUNTIME].map(q => tooAlike(p, q)).filter(Boolean));

function validate({heroes, presets}) {
  const ids = new Set(RUNTIME.map(p => p.id)), looks = new Map();
  for (const p of presets) {
    const fail = message => { throw new Error(`${p.id}: ${message}`); };
    if (!/^[a-z0-9-]+$/.test(p.id) || ids.has(p.id)) fail('id is not unique');
    ids.add(p.id);
    if (p.race !== 'human' || !Object.hasOwn(data.manifest.roles, p.role)) fail('unknown race or role');
    const person = select({picks: p.picks, colours: p.colours, id: p.id}, data);
    if (!weapons.has(p.weaponId)) fail(`unknown weapon ${p.weaponId}`);
    if (p.weaponClass !== weapons.get(p.weaponId)) fail('weaponClass does not match the weapon');
    const hero = p.id === heroes.human;
    if (!(hero ? ['hero', undefined] : ['knight', 'bandit']).includes(p.faction)) fail(`bad faction ${p.faction}`);
    if (!hero && !(RANKS.has(p.rank) && ROLES.has(p.combatRole))) fail(`bad rank or combatRole`);
    const {headgear, armour} = person.slots;
    const armoured = p.picks.some(x => /^(headgear|armour|pelvis|pauldrons|bracers|gloves|kneeguards|shins)\.(?!none)|^footwear\.steel/.test(x));
    if ((p.faction === 'knight' || hero) && !headgear && !armour) fail('needs a helm or a cuirass');
    if (p.faction === 'bandit' && armoured) fail('bandits wear no armour');
    const look = signature(person).full;
    if (looks.has(look)) fail(`looks like ${looks.get(look)}`);
    looks.set(look, p.id);
  }
  if (!presets.some(p => p.id === heroes.human)) throw new Error('hero is not a preset');
  for (const faction of ['knight', 'bandit']) {
    const n = presets.filter(p => p.faction === faction && p.id !== heroes.human).length;
    if (n < 10) throw new Error(`only ${n} ${faction} presets`);
  }
}

test('the parsed sources are not empty', () => {
  assert.ok(weapons.size > 40);
  assert.deepEqual([...RANKS], ['Normal', 'Veteran', 'Elite', 'Boss']);
  assert.deepEqual([...ROLES], ['brawler', 'skirmisher', 'guard']);
});

test('every human preset composes, has a real weapon and fits its faction', () => validate(file));

test('the validator rejects bad presets', () => {
  const broken = (change, message) => {
    const copy = structuredClone(file);
    change(copy.presets.find(p => p.faction === 'bandit'), copy);
    assert.throws(() => validate(copy), message);
  };
  broken(p => p.picks.push('armour.steel_cuirass'), /bandits wear no armour|ruled out|not allowed|two picks/);
  broken(p => p.picks.push('headgear.steel_helm', 'hat.none'), /bandits wear no armour|ruled out|not allowed|two picks/);
  broken(p => { p.weaponId = 'BowHuman'; }, /unknown weapon/);
  broken(p => { p.weaponClass = 'bow'; }, /weaponClass/);
  broken(p => { p.rank = 'Legend'; }, /rank/);
  broken(p => { p.id = 'human-hero'; }, /not unique/);
  broken((p, copy) => copy.presets.push({...p, id: 'human-twin'}), /looks like/);
});

test('our presets differ visibly from each other and from the runtime presets', () => assert.deepEqual(alikePairs(file.presets), []));

// Earlier versions of our presets that looked like another one; they stay here as red cases for the rule.
const TOO_ALIKE_BEFORE = [
  {"id":"human-bandit-lieutenant","role":"bandit-captain","picks":["body.lean","skin.tan","hairColour.blond","face.plain","hair.under-crop","beard.boxed","hat.floppy","mask.none","top.shirt","legwear.trousers","outer.coat","footwear.boots","belt.rope"],"colours":{"top":"Slate","outer":"Mud","hat":"Jerkin"}},
  {"id":"human-bandit-chief","role":"bandit-captain","picks":["body.strong","skin.tan","hairColour.brown","face.plain","hair.under-crop","hat.headscarf","top.shirt","sleeves.shirt-short","legwear.trousers","outer.vest","arms.armband","footwear.boots","belt.leather","pouch.left"],"colours":{"top":"Slate","legwear":"Jerkin","outer":"Ochre","hat":"Ochre"}},
  {"id":"human-bandit-bruiser","role":"bandit-thug","picks":["body.strong","skin.tan","hairColour.black","face.stubble","hair.buzz","beard.moustache","top.tunic","legwear.trousers","arms.wraps","footwear.boots","belt.rope"],"colours":{"top":"Linen","legwear":"MossDark"}},
  {"id":"human-bandit-scarfed-woman","role":"bandit-thug","picks":["body.female","skin.tan","hairColour.brown","face.plain","hair.crown-braid","hat.headscarf","top.tunic","legwear.trousers","arms.wraps","footwear.wraps","belt.leather"],"colours":{"top":"Plum","hat":"Ochre"}},
  {"id":"human-bandit-old-hand","role":"bandit-lurker","picks":["body.reference","skin.tan","hairColour.white","face.plain","injury.hook-hand","beard.goatee","hat.hood","top.shirt","sleeves.shirt-short","legwear.trousers","outer.vest","footwear.boots","belt.rope"],"colours":{"top":"Bone","legwear":"Jerkin","outer":"Moss","hat":"Wine"}},
  {"id":"human-knight-captain","role":"knight-captain","picks":["body.strong","skin.tan","hairColour.grey","face.plain","hair.horseshoe","beard.full","legwear.trousers","armour.steel_cuirass","pelvis.steel_fauld","pauldrons.steel_pauldrons","bracers.steel_bracers","gloves.steel_gauntlets","kneeguards.steel_cuisses","shins.steel_greaves","footwear.steel_sabatons","top.shirt","sleeves.shirt-short"]},
  {"id":"human-knight-champion","role":"knight-captain","picks":["body.strong","skin.tan","hairColour.black","face.plain","beard.full","legwear.trousers","headgear.steel_helm","armour.steel_cuirass","pelvis.steel_fauld","pauldrons.steel_pauldrons","bracers.steel_bracers","gloves.steel_gauntlets","kneeguards.steel_cuisses","shins.steel_greaves","footwear.steel_sabatons","top.shirt","sleeves.shirt-short"]},
];

test('the difference rule rejects the earlier near-twins', () => {
  const find = id => TOO_ALIKE_BEFORE.find(p => p.id === id) ?? RUNTIME.find(p => p.id === id);
  for (const [a, b] of [['human-bandit-lieutenant','human-captain-coat'], ['human-bandit-chief','human-captain-scarf'], ['human-bandit-bruiser','human-thug-fat'], ['human-bandit-scarfed-woman','human-thug-woman'], ['human-bandit-old-hand','human-thug-hook'], ['human-knight-captain','human-knight-champion']]) assert.ok(tooAlike(find(a), find(b)), `${a} ~ ${b}`);
});
