// Collision spec check for the surprise kit pieces (env-surprise-*): every piece must declare simple collision proxies,
// the clearances of its openings, and what is non-collidable. Used by `assets prepare/validate` and by tests.
export function checkCollisionSpec(spec, { collisionGlbExists = true } = {}) {
  const id = spec.id ?? '?';
  if (!String(id).startsWith('env-surprise-')) return [];
  const issues = [];
  const cs = spec.collisionSpec;
  if (!cs) return [`${id}: collisionSpec missing (rebuild with tools/gen/surprises.py)`];
  if (!Array.isArray(cs.proxies) || cs.proxies.length < 1) issues.push(`${id}: no collision proxies`);
  for (const p of cs.proxies ?? []) {
    if (!['Box', 'Hull'].includes(p.fidelity)) issues.push(`${id}: proxy ${p.name} fidelity ${p.fidelity} is not Box/Hull`);
    if (!Array.isArray(p.sizeStuds) || p.sizeStuds.length !== 3 || p.sizeStuds.some((v) => !(v > 0))) issues.push(`${id}: proxy ${p.name} has a bad size`);
    if (!Array.isArray(p.centerStuds) || p.centerStuds.some((v) => !Number.isFinite(v))) issues.push(`${id}: proxy ${p.name} has a bad centre`);
  }
  if (!Array.isArray(cs.nonCollidable) || cs.nonCollidable.length < 1) issues.push(`${id}: nonCollidable list missing`);
  for (const o of cs.passable ?? []) {
    if ((o.blockedBy ?? []).length) issues.push(`${id}: opening ${o.name} is blocked by ${o.blockedBy.join(', ')}`);
  }
  if (!cs.farLod && !(cs.surfaceCoverage >= 0.25)) issues.push(`${id}: surfaceCoverage ${cs.surfaceCoverage} < 0.25 (proxies miss most of the visible solid)`);
  if (!collisionGlbExists) issues.push(`${id}: assets/export/${id}-collision.glb missing`);
  return issues;
}
