// Part schema of the character kits (docs/CHARACTER-VARIANTS.md, "Part schema"): builds the parts file of a
// manifest kit, and reads the orc spec into the same shape (read-only). No dependencies.
export const PART_ORDER = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(s => ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(p => s + p))];
export const MATERIAL_SLOTS = ['leather', 'metal', 'cloth', 'trim'];

export const fill = (template, values) => template.replace(/\{(\w+)\}/g, (_, key) => values[key]);
export const meshOf = (spec, piece, family, headKind) => spec.fits[family][piece] ?? spec.headFits[headKind][piece];
export const headName = (manifest, face, headKind) => (face === 'plain'
  ? fill(manifest.names.plainHead, {headKind})
  : fill(manifest.names.faceHead, {face: face.split('-').map(w => w[0].toUpperCase() + w.slice(1)).join('')}));
export const partId = (slot, option, slots) => (slot === 'sleeves' && option !== 'none' ? `sleeves.${slots.top}-${option}` : `${slot}.${option}`);

// Armour slots (orc vocabulary) exist only in a recipe that picks them: seeded people never wear them.
export const ARMOUR_SLOTS = ['headgear', 'armour', 'pelvis', 'pauldrons', 'bracers', 'gloves', 'kneeguards', 'shins'];
// The armour style of an option: in the armour slots "steel" unless it names another; elsewhere (sabatons) only an
// option that names one has a style, so ordinary clothes go with every style.
export function styleOf(manifest, slot, option) {
  if (option === 'none') return null;
  const style = manifest[slot]?.[option]?.style ?? (ARMOUR_SLOTS.includes(slot) ? 'steel' : null);
  if (style && !Object.hasOwn(manifest.armourStyles, style)) throw new Error(`${slot}.${option}: unknown armour style ${style}`);
  return style;
}

// The worn pieces of one slot: {piece, mesh}; piece is null for a mesh that is not a fitted base piece.
export function slotPieces({manifest, spec}, slot, slots, family, headKind) {
  const option = slots[slot];
  const fitted = piece => ({piece, mesh: meshOf(spec, piece, family, headKind)});
  if (option === 'none') return [];
  if (slot === 'hair') return meshOf(spec, option, family, headKind) ? [fitted(option)] : [{piece: null, mesh: fill(manifest.names.hair, {style: option})}];
  if (slot === 'beard') return [{piece: null, mesh: fill(manifest.names.beard, {style: option, suffix: manifest.beardSuffix[headKind] ?? ''})}];
  const def = slot === 'sleeves' ? manifest.sleeves[slots.top][option] : manifest[slot][option];
  return (Array.isArray(def) ? def : def?.pieces ?? []).map(fitted);
}

export function buildParts(data) {
  const {manifest, spec, baseSpec} = data;
  const {names} = manifest;
  const base = Object.fromEntries(baseSpec.pieces.map(p => [p.name, p]));
  const hosts = Object.fromEntries(spec.meshes.map(m => [m.name, m.r15Part]));
  const bodies = [...new Map(Object.values(manifest.bodies).map(b => [`${b.family}/${b.headKind}`, b])).values()];
  const headKinds = [...new Set(bodies.map(b => b.headKind))];
  const uniq = list => [...new Set(list)];

  // Material slots of a fitted mesh come from its base piece.
  const materialSlots = (piece, mesh) => {
    const source = base[fill(names.basePiece, {piece})] ?? spec.meshes.find(m => m.name === mesh && m.materials);
    if (!source) throw new Error(`${piece}: no base piece, so no materials`);
    return uniq(source.materials.map(material => {
      // Dyeable materials carry the dye prefix; armour materials are named by their role and listed whole.
      const prefix = fill(names.dye, {name: ''});
      const name = material.startsWith(prefix) ? material.slice(prefix.length) : material;
      if (!Object.hasOwn(manifest.materialSlots, name)) throw new Error(`${piece}: unmapped material ${material}`);
      const slot = manifest.materialSlots[name];
      if (slot !== null && !MATERIAL_SLOTS.includes(slot)) throw new Error(`${material}: unknown material slot ${slot}`);
      return slot;
    }).filter(Boolean));
  };
  // Lookup key: (r15Part, bodyType, bodyStyle), "*" matches any. Body pieces vary by family, head pieces by head kind.
  const entry = (piece, mesh, family, headKind) => {
    if (!Number.isFinite(spec.triangles[mesh])) throw new Error(`no triangle count for ${mesh}`);
    const r15Part = hosts[mesh] ?? base[fill(names.basePiece, {piece})]?.r15Part ?? mesh.split('_').find(w => PART_ORDER.includes(w)) ?? null;
    const onHead = r15Part === 'Head';
    const slots = piece ? materialSlots(piece, mesh) : [];
    return {mesh, r15Part, bodyType: onHead ? '*' : family, bodyStyle: onHead ? headKind : '*', triangles: spec.triangles[mesh],
      ...slots.length ? {materialSlots: slots} : {}};
  };

  // Shared parts (body, face, hair, ...) belong to every culture; clothes to the group that claims them.
  const groups = Object.entries(manifest.cultureGroups);
  const culturesOf = (slot, id) => {
    const option = id.slice(slot.length + 1);
    const claims = o => (slot === 'sleeves' ? option.startsWith(`${o}-`) : o === option);
    const own = option === 'none' ? [] : groups.filter(([, g]) => g.slots?.[slot === 'sleeves' ? 'top' : slot]?.some(claims)).map(([n]) => n);
    if (manifest.sharedOptions[slot]?.includes(option)) return [...manifest.cultures.default, ...own];
    if (own.length) return own;
    return ['body', 'face', 'hair', 'beard', 'injury'].includes(slot) ? groups.map(([n]) => n) : manifest.cultures.default;
  };
  const parts = [];
  const add = (id, slot, fits, meshesFor, {requires = [], excludes = [], recolour = [], tiers = Object.keys(manifest.rarities), style} = {}) => {
    const meshes = [], families = [], kinds = [];
    for (const {family, headKind} of bodies.filter(fits)) {
      families.push(family);
      kinds.push(headKind);
      for (const {piece, mesh} of meshesFor(family, headKind)) {
        if (!mesh) throw new Error(`${id}: ${piece} has no mesh for ${family}/${headKind}`);
        const e = entry(piece, mesh, family, headKind);
        const same = meshes.find(m => m.mesh === e.mesh && m.bodyType === e.bodyType && m.bodyStyle === e.bodyStyle);
        if (!same) meshes.push(e);
      }
    }
    const sexes = uniq(kinds.map(k => manifest.sexOfHeadKind[k]));
    const materials = uniq(meshes.flatMap(m => m.materialSlots ?? []));
    parts.push({
      id, race: manifest.race, sex: sexes.length === 1 ? sexes[0] : 'any', bodyFamily: uniq(families), slot,
      cultures: culturesOf(slot, id), tags: manifest.tags[id] ?? manifest.defaultTags,
      requires, excludes, status: 'built',
      ...materials.length ? {materialSlots: materials} : {}, tiers: materials.length ? tiers : [],
      ...recolour.length ? {recolour} : {},
      ...style ? {style} : {},
      ...manifest.itemIds[id] ? {itemId: manifest.itemIds[id]} : {},
      meshes,
    });
  };
  const all = () => true;
  const styleFits = style => (style ? b => manifest.armourStyles[style].families.includes(b.family) : all);
  const worn = (slot, option, extra = {}) => (family, headKind) => slotPieces(data, slot, {...extra, [slot]: option}, family, headKind);
  const plain = mesh => ({piece: null, mesh});

  for (const [body, {family, headKind}] of Object.entries(manifest.bodies)) {
    add(`body.${body}`, 'body', b => b.family === family && b.headKind === headKind, () => [
      ...manifest.bodySwapFamilies.includes(family) ? PART_ORDER.filter(p => p !== 'Head' && !/(Hand|Foot)$/.test(p)).map(p => plain(fill(names.bodyPart, {part: p, family}))) : [],
      ...(manifest.familyAddons[family] ?? []).map(plain),
    ]);
  }
  for (const face of uniq([...Object.values(manifest.face).flat(), ...Object.values(manifest.injury).map(i => i.face).filter(Boolean)])) {
    const fits = b => manifest.face[b.headKind].includes(face) || Object.values(manifest.injury).some(i => i.face === face && i.headKinds.includes(b.headKind));
    add(`face.${face}`, 'face', fits, (family, headKind) => [plain(headName(manifest, face, headKind))],
      {excludes: (manifest.faceExcludes[face] ?? []).map(s => `slot:${s}`)});
  }
  for (const [option, def] of Object.entries(manifest.injury)) {
    if (option === 'none') continue;
    const fits = b => (!def.headKinds || def.headKinds.includes(b.headKind)) && (!def.families || def.families.includes(b.family));
    add(`injury.${option}`, 'injury', fits, (family, headKind) => [
      ...worn('injury', option)(family, headKind), ...[...def.swaps ?? [], ...def.addons ?? []].map(plain)],
    {requires: def.face ? [`face.${def.face}`] : []});
  }
  for (const [slot, table] of [['hair', manifest.hairStyle], ['beard', manifest.beard]]) {
    const under = slot === 'hair' ? manifest.underHat : {};
    for (const option of uniq([...Object.values(table).flat(), ...Object.values(under).flatMap(Object.keys)])) {
      if (option === 'none') continue;
      const hat = Object.values(under).some(u => Object.hasOwn(u, option));
      add(`${slot}.${option}`, slot, b => table[b.headKind].includes(option) || Object.hasOwn(under[b.headKind] ?? {}, option), worn(slot, option),
        {requires: hat ? Object.entries(manifest.hat).filter(([, d]) => d.underHat).map(([h]) => `hat.${h}`) : []});
    }
  }
  for (const [top, options] of Object.entries(manifest.sleeves)) {
    for (const option of Object.keys(options).filter(o => o !== 'none')) {
      add(`sleeves.${top}-${option}`, 'sleeves', all, worn('sleeves', option, {top}), {requires: [`top.${top}`]});
    }
  }
  const dyeOf = (slot, option) => (slot === 'legwear' ? manifest.dye.legwear[option] ?? manifest.dye.legwear : manifest.dye[slot]?.[option])?.colours;
  for (const slot of ['top', 'legwear', 'legwraps', 'overlay', 'outer', 'arms', 'hat', 'mask', 'footwear', 'belt', 'pouch',
    'headgear', 'armour', 'pelvis', 'pauldrons', 'bracers', 'gloves', 'kneeguards', 'shins']) {
    for (const [option, def] of Object.entries(manifest[slot])) {
      if (option === 'none') continue;
      const style = styleOf(manifest, slot, option);
      add(`${slot}.${option}`, slot, styleFits(style), worn(slot, option), {
        style,
        requires: (def.tops ?? []).map(t => `top.${t}`),
        excludes: [...def.replacesSleeves ? ['sleeves'] : [], ...def.blocks ?? [], ...def.hidesHair ? ['hair'] : [], ...def.hidesBeard ? ['beard'] : [], ...def.excludes ?? []].map(s => `slot:${s}`),
        tiers: def.tiers,
        recolour: dyeOf(slot, option),
      });
    }
  }
  return {
    generatedBy: 'node tools/human-compose.mjs parts', kit: manifest.kit, race: manifest.race,
    maxTriangles: manifest.maxTriangles, skinTones: manifest.skin, hairColours: manifest.hairColour,
    tierMaterialSets: manifest.rarities, parts,
  };
}

export const renderParts = data => {
  const {parts, ...kit} = buildParts(data);
  const head = JSON.stringify(kit, null, 2).slice(0, -2);
  return `${head},\n  "parts": [\n${parts.map(p => `    ${JSON.stringify(p)}`).join(',\n')}\n  ]\n}\n`;
};

// Exact bodyType / bodyStyle wins over "*". bodyStyles maps r15Part to the chosen body style.
export function meshFor(part, r15Part, bodyType, bodyStyle, mesh) {
  const score = m => (m.bodyType === bodyType ? 2 : 0) + (m.bodyStyle === bodyStyle ? 1 : 0);
  const fits = part.meshes.filter(m => (mesh === undefined || m.mesh === mesh) && m.r15Part === r15Part && [bodyType, '*'].includes(m.bodyType) && [bodyStyle, '*'].includes(m.bodyStyle));
  return fits.sort((a, b) => score(b) - score(a))[0] ?? null;
}

// Read-only adapter of the orc variant spec: one part per style. Part ids are unsigned; mesh refs keep the content signature.
export function orcKit(spec) {
  const parts = new Map();
  for (const m of spec.modules) {
    const body = m.kind === 'body';
    const def = body ? {category: 'body', excludesSlots: []} : spec.styles[m.style];
    const id = body ? `body.${m.style}` : `${def.category}.${m.style}`;
    if (!parts.has(id)) parts.set(id, {id, race: spec.race.toLowerCase(), slot: def.category, excludes: def.excludesSlots.map(s => `slot:${s}`), status: 'built', meshes: []});
    parts.get(id).meshes.push({mesh: m.id, r15Part: m.r15Part, slot: m.slot, bodyType: m.fittedForBodyType ?? '*', bodyStyle: body ? m.style : m.bodyStyle ?? '*', triangles: m.triangles});
  }
  return {kit: 'orc-variants', race: spec.race.toLowerCase(), maxTriangles: spec.budgets.maxCharacterTriangles, skinTones: Object.keys(spec.skinTones), parts: [...parts.values()]};
}

// An orc recipe as a named preset: every pick explicit.
export function orcPreset(spec, recipe) {
  const byId = new Map(spec.modules.map(m => [m.id, m]));
  // Several modules of one style can share (r15Part, bodyType, bodyStyle), so a preset names the mesh.
  const picks = recipe.moduleIds.map(id => {
    const m = byId.get(id);
    if (!m) throw new Error(`${recipe.id}: unknown module ${id}`);
    return {part: m.kind === 'body' ? `body.${m.style}` : `${spec.styles[m.style].category}.${m.style}`, r15Part: m.r15Part, mesh: m.id};
  });
  return {name: recipe.id, bodyType: recipe.bodyType, bodyStyles: recipe.bodyStyles, skinTone: recipe.skinTone, recolour: recipe.recolor, picks};
}
