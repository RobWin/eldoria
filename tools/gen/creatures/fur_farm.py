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
        return np.clip(col, 0, 1), np.clip(height, 0, 1), np.clip(rough, 0.04, 1)

    return fur_maps


def pick(tb, part, ch, chans, thr, key):
    pi = tb.part_names.index(part)
    mk = (tb.part == pi) & (tb.raw[:, chans.index(ch)] > thr)
    p = tb.pos[mk]
    return p[np.argmax(key(p))] if len(p) else tb.pos[tb.part == pi][0]
