"""Shared engine of the farm-mammal fur maps (pig, sheep, goat, cow, horse), used by fur_species.py through the
species modules fur_pig.py, fur_sheep.py, fur_goat.py, fur_cow.py, fur_horse.py. Own work, Blender's bundled Python,
no side effects on import; nothing here imports pig.py, sheep.py, ... (they run on import).

A species module defines CHANNELS (colour zones read from the flat material names), CRISP (zones that keep hard edges:
eyes, hooves, nostrils, horns), PAL (sRGB colours), ST (strand structure), STRAND (length/width multipliers that adapt
the strands to the texel size) and optionally  tint(base, ctx) / strand_mul(ctx) / surface(col, h, rough, nz, ctx) /
growth(ctx) for its own look. make_fur_maps(module) returns the fur_maps(S, tm) function used by fur_species.build_maps.
"""
import numpy as np

import fur_species as FS

sstep, iso = FS.sstep, FS.iso


def rgb(*v):
    return np.array(v, np.float32) / 255


def make_fur_maps(m):
    idx = {c: i for i, c in enumerate(m.CHANNELS)}
    soft = [i for c, i in idx.items() if c not in m.CRISP]
    crisp = [(c, i) for c, i in idx.items() if c in m.CRISP]
    pal = {c: rgb(*v) for c, v in m.PAL.items()}

    def fur_maps(S, tm):
        P, N, W, pn, L = S["P"], S["N"], S["W"], S["pn"].astype(str), S["L"]
        n = len(P)
        leg = np.char.startswith(pn, "UpperLeg") | np.char.startswith(pn, "LowerLeg")
        fw = W[:, soft] / np.maximum(W[:, soft].sum(1, keepdims=True), 1e-6)
        fw = np.clip(fw + (iso(P, 0.03, 13)[:, None] - 0.5) * m.RAGGED, 0, None)
        fw /= fw.sum(1, keepdims=True) + 1e-9
        base = sum(fw[:, j:j + 1] * pal[m.CHANNELS[i]] for j, i in enumerate(soft))
        base = base * (1 + 0.16 * (iso(P, 0.2, 17) - 0.5)[:, None])
        ctx = dict(P=P, N=N, W=W, pn=pn, L=L, fw=fw, idx=idx, soft=soft, tm=tm, S=S, leg=leg, n=n, pal=pal,
                   low=np.char.startswith(pn, "LowerLeg"))
        if hasattr(m, "tint"):
            base = m.tint(base, ctx)
        lg, wd = m.strand_mul(ctx) if hasattr(m, "strand_mul") else (1.0, 1.0)
        nz = FS.strands(S, m.ST, tm, lg_mul=lg * m.STRAND[0], wid_mul=wd * m.STRAND[1])
        calm = 1 - m.CALM * FS.sstep(np.abs((N * S["g"]).sum(1)), 0.4, 0.9)
        col, tips = FS.modulate(base, nz, m.ST, calm)
        height = 0.42 * (0.5 + (nz["strand"] - 0.5) * 1.5) + 0.28 * nz["fine"] + 0.15 * nz["fine2"] + 0.15 * nz["clump"]
        rough = 0.8 + 0.14 * (nz["fine"] - 0.5) + 0.08 * (nz["strand"] - 0.5) - 0.06 * tips
        ctx["nz"], ctx["tips"], ctx["calm"] = nz, tips, calm
        if hasattr(m, "surface"):
            col, height, rough = m.surface(col, height, rough, nz, ctx)
        pores = iso(P, 3.5 * tm, 43)
        for c, i in crisp:
            w = FS.sstep(W[:, i] + (iso(P, 0.01, 41) - 0.5) * 0.2, 0.35, 0.6)
            r_, h_ = m.CRISP[c]
            col = col * (1 - w[:, None]) + pal[c] * (0.85 + 0.3 * pores)[:, None] * w[:, None]
            height = height * (1 - w) + (0.5 + 0.2 * (pores - 0.5)) * h_ * w + 0.5 * (1 - h_) * w
            rough = rough * (1 - w) + r_ * w
        if hasattr(m, "post"):
            col, height, rough = m.post(col, height, rough, ctx)
        return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)

    return fur_maps


BIRD_PARTS = ["Body", "Neck", "Head", "Tail", "Wing_L", "Wing_R", "UpperLeg_L", "UpperLeg_R", "Foot_L", "Foot_R"]


def bird_growth(c, tail_up=0.0):
    """Feather growth: body and wings sweep back and down, neck feathers run down towards the body, head forward to
    back, tail back (and up by tail_up), legs and feet down."""
    pn, DOWN, BACK = c["pn"], c["DOWN"], c["BACK"]
    g = np.zeros_like(c["g"])
    for key, v in (("Body", BACK + DOWN * 0.35), ("Neck", DOWN + BACK * 0.35), ("Head", BACK + DOWN * 0.1),
                   ("Wing", BACK + DOWN * 0.25), ("Tail", BACK + DOWN * 0.1 - DOWN * 2 * tail_up),
                   ("UpperLeg", DOWN), ("Foot", DOWN * 0.3 - BACK * 0.0 + np.array([0, -0.7, 0], np.float32))):
        g[np.char.startswith(pn, key)] = v / np.linalg.norm(v)
    return g


def feathers(c, col, h, sizes, strength=1.0, skip=("Foot", "UpperLeg")):
    """Directional overlapping feather scales: rows along the growth direction, every other row shifted by half a
    feather, a lighter field and a dark rim at the rounded free tip. sizes = {part prefix: (length, width)} in metres."""
    P, pn, g = c["P"], c["pn"], c["S"]["g"]
    a, _ = FS.frame(g)
    Ls = np.full(len(P), sizes["*"][0], np.float32)
    Ws = np.full(len(P), sizes["*"][1], np.float32)
    for k, (lg, wd) in sizes.items():
        if k != "*":
            mk = np.char.startswith(pn, k)
            Ls[mk], Ws[mk] = lg, wd
    s = (P * g).sum(1) / Ls + (iso(P, 0.05, 81) - 0.5) * 0.4
    row = np.floor(s)
    t = (P * a).sum(1) / Ws + 0.5 * (row % 2)
    x = t - np.floor(t) - 0.5
    fy = s - row
    q = fy + 1.3 * x * x
    rim = FS.sstep(q, 0.86, 1.0) * (1 - FS.sstep(q, 1.0, 1.3))
    lite = 0.86 + 0.26 * FS.sstep(fy, 0.0, 0.9)
    w = (1.0 - np.isin(np.char.partition(pn, "_")[:, 0], list(skip)).astype(np.float32)) * strength
    col = col * (1 + w * (lite - 1 - 0.38 * rim))[:, None]
    h = h * (1 - 0.7 * w) + w * (0.4 + 0.5 * FS.sstep(fy, 0.0, 0.9) - 0.55 * rim)
    return col, h


def leg_scales(c, col, h, mask, scale=0.007):
    """Scaly shank/foot skin: small plates separated by darker grooves."""
    P = c["P"]
    n1 = 1 - np.abs(2 * iso(P, scale, 91) - 1)
    groove = 1 - FS.sstep(n1, 0.12, 0.4)
    col = col * (1 - 0.35 * groove * mask)[:, None]
    h = h * (1 - mask) + (0.65 - 0.4 * groove) * mask
    return col, h


def pick(tb, part, ch, chans, thr, key):
    pi = tb.part_names.index(part)
    mk = (tb.part == pi) & (tb.raw[:, chans.index(ch)] > thr)
    p = tb.pos[mk]
    return p[np.argmax(key(p))] if len(p) else tb.pos[tb.part == pi][0]
