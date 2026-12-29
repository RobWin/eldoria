// Frozen list of the env-elfland-* modules in the uploaded pack (the same list as UPLOADED in tools/gen/elfland_pack.py),
// and the newer modules that are built but NOT uploaded. Every elfland spec belongs to exactly one of the two.
const full = names => names.trim().split(/\s+/).map(n => `env-elfland-${n}`);

export const UPLOADED = full(`
    banner-leaf bridge-arched-32 bridge-portal bridge-rope-32 fairy-ring fern-giant garden-bed gate-arch ground-leaf-litter
    ground-moss ground-paving-ivory ground-roots hanger hollow-door lantern-hanging lantern-post moon-pool moon-ruin-arch
    moon-shrine mound mushroom-glow-a mushroom-glow-b platform-bracket platform-deck-16 platform-deck-32 platform-railing-16
    platform-railing-8 platform-railing-gate platform-ring-quarter root-arch root-curtain root-ground-a root-ground-b
    rune-stone signpost spirit-totem spring-spout stair-landing-end stair-spiral-quarter stair-straight statue-warden
    tree-crown-blossom tree-crown-gold tree-crown-green tree-crown-lobe-blossom tree-crown-lobe-gold tree-crown-lobe-green
    tree-fork-top tree-limb-a tree-limb-b tree-root-base tree-trunk-a tree-trunk-b vine-hanging walkway-straight-16
`);

export const NOT_UPLOADED = full(`
    bridge-wood-arched-32 fence-rail-8 lantern-post-wood path-curve-90 path-plaza-24 path-straight-16 shrine-stone
    tree-blossom-a tree-blossom-b waterfall-rim
`);
