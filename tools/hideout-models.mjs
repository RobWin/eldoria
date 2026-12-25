#!/usr/bin/env node
// Generates src/shared/Eldoria/HideoutModels.luau (runtime data of the uploaded hideout models) from tracked files only:
//   assets/specs/hideout-<stage>.json            modules + extents, collision proxies, runtime contract (stash, lights)
//   assets/catalog/models/hideout-<stage>.json   the current Roblox Model asset id
//   tools/gen/hideout.py, hideout_lib.py         the flat colours (glow(...) hex, window glass colour and alpha)
// Blender axes (x, y, z up, door side -Y) become Roblox axes (x, y up, z = -Blender y): v_game = P * v_blender.
// Usage: node tools/hideout-models.mjs [--check]   (--check exits 1 when the committed file differs; used by the tests)
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

export const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
export const OUTPUT = path.join(ROOT, 'src/shared/Eldoria/HideoutModels.luau');
export const STAGES = ['campfire', 'tent', 'house'];
const read = (rel) => fs.readFileSync(path.join(ROOT, rel), 'utf8');
const json = (rel) => JSON.parse(read(rel));

const clean = (v, digits = 4) => {
  const r = Math.round(v * 10 ** digits) / 10 ** digits;
  return Object.is(r, -0) ? 0 : r;
};
const num = (v) => String(clean(v));
const list = (a) => `{ ${a.map(num).join(', ')} }`;
const str = (s) => JSON.stringify(s);

// Blender rotation Rz * Ry * Rx (degrees) as a row-major matrix.
export function blenderRotation([x, y, z]) {
  const [a, b, c] = [x, y, z].map((d) => (d * Math.PI) / 180);
  const [sa, ca, sb, cb, sc, cc] = [Math.sin(a), Math.cos(a), Math.sin(b), Math.cos(b), Math.sin(c), Math.cos(c)];
  return [
    [cc * cb, cc * sb * sa - sc * ca, cc * sb * ca + sc * sa],
    [sc * cb, sc * sb * sa + cc * ca, sc * sb * ca - cc * sa],
    [-sb, cb * sa, cb * ca],
  ];
}
// game = P * blender: x = x, y = z, z = -y.
const P = [[1, 0, 0], [0, 0, 1], [0, -1, 0]];
const mul = (A, B) => A.map((row) => [0, 1, 2].map((j) => row.reduce((s, v, k) => s + v * B[k][j], 0)));
const transpose = (A) => [0, 1, 2].map((i) => [0, 1, 2].map((j) => A[j][i]));
export const gameRotation = (deg) => mul(mul(P, blenderRotation(deg)), transpose(P)); // R_g = P R_b P^T
export const gameVector = ([x, y, z]) => [x, z, -y];

// Flat colours: glow("name", "#HEX", ...) in the generators, the glass material and its alpha.
export function flatColours() {
  const src = read('tools/gen/hideout.py') + '\n' + read('tools/gen/hideout_lib.py');
  const out = {};
  for (const m of src.matchAll(/glow\(\s*"([^"]+)"\s*,\s*"#([0-9A-Fa-f]{6})"/g)) out[m[1]] = { hex: m[2], neon: true };
  const glass = src.match(/material\("Hideout \| (window glass)",\s*"#([0-9A-Fa-f]{6})"/);
  const alpha = src.match(/inputs\["Alpha"\]\.default_value\s*=\s*([0-9.]+)/);
  if (!glass || !alpha) throw new Error('window glass colour or alpha not found in tools/gen/hideout_lib.py');
  out[glass[1]] = { hex: glass[2], neon: false, alpha: Number(alpha[1]) };
  return out;
}
const rgb = (hex) => [0, 2, 4].map((i) => parseInt(hex.slice(i, i + 2), 16));

const CAMERA_SOLID = /^(wall-|gable-|roof-)|^canvas$/; // walls, roofs, gables and the tent canvas also stop the camera

export function stageData(stage, colours) {
  const spec = json(`assets/specs/hideout-${stage}.json`);
  const side = json(`assets/catalog/models/hideout-${stage}.json`);
  const assets = side.ids.filter((i) => i.type === 'Model' && i.state === 'current');
  if (assets.length !== 1) throw new Error(`${stage}: sidecar needs exactly one current Model id`);
  const sheet = spec.textures.sheetPerModule;
  const modules = spec.modules.map((m) => {
    const out = { name: m.name, extent: [m.extentStuds[0], m.extentStuds[2], m.extentStuds[1]] };
    if (sheet[m.name] === null) {
      const label = m.materials[0].replace(/^Hideout \| /, '').replace(/_Neon$/, '');
      const c = colours[label];
      if (!c) throw new Error(`${stage}/${m.name}: no flat colour for material "${m.materials[0]}"`);
      out.flat = {
        color: rgb(c.hex),
        material: c.neon ? 'Neon' : 'Glass',
        transparency: c.neon ? 0 : clean(1 - c.alpha, 2),
      };
    }
    return out;
  });
  const names = new Set(modules.map((m) => m.name));
  const contract = spec.runtimeContract;
  const stash = contract.stash;
  const lights = contract.lights.map((l) => {
    if (!names.has(l.module)) throw new Error(`${stage}: light module ${l.module} missing`);
    return { ...l, fire: l.module === 'flame' || l.module === 'ember' };
  });
  const proxies = spec.collisionSpec.proxies.map((p) => {
    if (!names.has(p.module)) throw new Error(`${stage}: proxy ${p.name} has no module ${p.module}`);
    const r = gameRotation(p.rotationDeg);
    return {
      name: p.name,
      module: p.module,
      size: [p.sizeStuds[0], p.sizeStuds[2], p.sizeStuds[1]],
      pos: gameVector(p.centerStuds),
      rot: r.flat(),
      camera: CAMERA_SOLID.test(p.module),
    };
  });
  return {
    stage,
    assetId: assets[0].id,
    chest: { module: stash.module, centre: [stash.bottomCentre[0], stash.bottomCentre[1] + stash.size[1] / 2, stash.bottomCentre[2]] },
    modules,
    proxies,
    lights,
  };
}

export function render() {
  const colours = flatColours();
  const o = [];
  o.push('--!strict');
  o.push('--[[');
  o.push('\tGENERATED by tools/hideout-models.mjs - do not edit; run `node tools/hideout-models.mjs` after a spec changes.');
  o.push('\tSources: assets/specs/hideout-*.json, assets/catalog/models/hideout-*.json, tools/gen/hideout*.py (flat colours).');
  o.push('\tRuntime data of the uploaded hideout models (docs/HIDEOUT-MODELS.md). Game axes: x, y up, z towards the door,');
  o.push('\tstuds, relative to the plot centre on the ground. modules: extent = size of the MeshPart (x, y, z); a flat module');
  o.push('\thas no SurfaceAppearance and gets its colour here. proxies: collision boxes, size (x, y, z), pos, rot (row-major');
  o.push('\t3x3 of a CFrame); camera = also stops the camera. chest = where the chest module centre must land.');
  o.push(']]');
  o.push('');
  o.push('return {');
  o.push('\tstages = {');
  for (const stage of STAGES) {
    const d = stageData(stage, colours);
    o.push(`\t\t${stage} = {`);
    o.push(`\t\t\tassetId = ${d.assetId},`);
    o.push(`\t\t\tprefix = ${str(`Hideout ${stage} | MOD `)},`);
    o.push(`\t\t\tchest = { module = ${str(d.chest.module)}, centre = ${list(d.chest.centre)} },`);
    o.push('\t\t\tmodules = {');
    for (const m of d.modules) {
      o.push('\t\t\t\t{');
      o.push(`\t\t\t\t\tname = ${str(m.name)},`);
      o.push(`\t\t\t\t\textent = ${list(m.extent)},`);
      if (m.flat) {
        o.push(
          `\t\t\t\t\tflat = { color = ${list(m.flat.color)}, material = ${str(m.flat.material)}, transparency = ${num(m.flat.transparency)} },`,
        );
      }
      o.push('\t\t\t\t},');
    }
    o.push('\t\t\t},');
    o.push('\t\t\tproxies = {');
    for (const p of d.proxies) {
      o.push('\t\t\t\t{');
      o.push(`\t\t\t\t\tname = ${str(p.name)},`);
      o.push(`\t\t\t\t\tmodule = ${str(p.module)},`);
      o.push(`\t\t\t\t\tsize = ${list(p.size)},`);
      o.push(`\t\t\t\t\tpos = ${list(p.pos)},`);
      o.push(`\t\t\t\t\trot = ${list(p.rot)},`);
      o.push(`\t\t\t\t\tcamera = ${p.camera},`);
      o.push('\t\t\t\t},');
    }
    o.push('\t\t\t},');
    o.push('\t\t\tlights = {');
    for (const l of d.lights) {
      o.push('\t\t\t\t{');
      o.push(`\t\t\t\t\tmodule = ${str(l.module)},`);
      o.push(`\t\t\t\t\tposition = ${list(l.position)},`);
      o.push(`\t\t\t\t\tcolor = ${list(l.color)},`);
      o.push(`\t\t\t\t\tbrightness = ${num(l.brightness)},`);
      o.push(`\t\t\t\t\trange = ${num(l.range)},`);
      o.push(`\t\t\t\t\tfire = ${l.fire},`);
      o.push('\t\t\t\t},');
    }
    o.push('\t\t\t},');
    o.push('\t\t},');
  }
  o.push('\t},');
  o.push('}');
  return o.join('\n') + '\n';
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const text = render();
  if (process.argv.includes('--check')) {
    const now = fs.existsSync(OUTPUT) ? fs.readFileSync(OUTPUT, 'utf8') : '';
    if (now.replace(/\r\n/g, '\n') !== text) {
      console.error('src/shared/Eldoria/HideoutModels.luau is out of date: run node tools/hideout-models.mjs');
      process.exit(1);
    }
  } else {
    fs.writeFileSync(OUTPUT, text);
    console.log('wrote', path.relative(ROOT, OUTPUT));
  }
}
