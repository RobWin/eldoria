"""Builds the Eldoria fantasy UI art. Run:
blender.exe --background --factory-startup --disable-autoexec --python assets.py -- [names...]
"""
import json
import math
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, "..", "icons"))
sys.dont_write_bytecode = True

import numpy as np
import icon_studio as I
from engine import *  # noqa

OUT = os.path.normpath(os.path.join(HERE, "..", "..", "..", "assets", "ui", "frames"))
SLICES = {}


def finish(name, cv, img, margins):
    out = stretch(cv, img)
    # supersampled -> final
    fin = resize_xy(out, cv.FW, cv.FH)
    os.makedirs(OUT, exist_ok=True)
    I.save_rgba(fin, os.path.join(OUT, name))
    SLICES[name] = {"left": margins[0], "top": margins[1], "right": margins[2], "bottom": margins[3],
                    "size": [cv.FW, cv.FH]}
    print("wrote", name, fin.shape)


def resize_xy(a, w, h):
    """2x box downsample (supersample factor S) in premultiplied space."""
    pm = a.copy()
    pm[..., :3] *= pm[..., 3:4]
    hh, ww = pm.shape[:2]
    assert hh == h * S and ww == w * S, (a.shape, w, h)
    pm = pm.reshape(h, S, w, S, 4).mean(axis=(1, 3))
    al = pm[..., 3:4]
    rgb = np.where(al > 1e-5, pm[..., :3] / np.maximum(al, 1e-5), 0)
    return np.concatenate([np.clip(rgb, 0, 1), al], -1).astype(np.float32)


def horiz_of(cv):
    return np.minimum(cv.Y, cv.H - cv.Y) < np.minimum(cv.X, cv.W - cv.X)


def corner_plate(cv, win_d, gem_at=40.0, gem_r=12.0, gemcol=(C(150, 24, 36), C(255, 120, 110))):
    X, Y = cv.X, cv.Y
    u, v = cv.u, cv.v
    d_sq = np.maximum(rrect(u, v, 35, 35, 31, 31, 11), (u + v - 108) / 1.414)
    d_sh = rrect(u, v, 52, 20, 48, 16, 10)
    d_sv = rrect(u, v, 20, 52, 16, 48, 10)
    d_raw = np.minimum(np.minimum(d_sq, d_sh), d_sv)
    d_plate = np.maximum(d_raw, win_d + 1.0)
    d_sh_raw = np.minimum(np.minimum(rrect(u - 1.5, v - 2.5, 35, 35, 31, 31, 11), rrect(u - 1.5, v - 2.5, 52, 20, 48, 16, 10)),
                          rrect(u - 1.5, v - 2.5, 20, 52, 16, 48, 10))
    shadow(cv, np.maximum(d_sh_raw, win_d + 1.0), sigma=2.6, strength=0.65)
    depth = -d_plate
    h = 4.6 + pill(depth / 5.0, 2.6)
    cv.paint(cov(d_plate), iron_color(cv), h=h, metal=0.55)
    cv.hgt = cv.hgt + cov(d_plate) * 0.4 * (fbm(X / 3.0, Y / 3.0, 31, 3) - 0.5)
    cv.paint(cov(np.abs(depth - 8.0) - 1.3), gold_color(cv, None), h=h + 0.9, metal=0.9)
    # gold lozenge finials on the strap ends + filigree arcs on the leather inside
    for (fx, fy) in ((66.0, 20.0), (20.0, 66.0)):
        dd = (np.abs(u - fx) * (1.5 if fy == 20.0 else 1.0) + np.abs(v - fy) * (1.5 if fx == 20.0 else 1.0)) / 1.414 - 6.0
        cv.paint(cov(dd), gold_color(cv, None, 1.0), h=h + 1.6 + 1.2 * np.clip(-dd / 6.0, 0, 1), metal=0.9)
    gd = np.hypot(u - gem_at, v - gem_at)
    ga = np.arctan2(v - gem_at, u - gem_at)
    gem(cv, gd, ga, gem_r, gemcol[0], gemcol[1])
    for (rx, ry, rr_) in ((19, 19, 4.2), (92 - 4, 20, 3.4), (20, 92 - 4, 3.4)):
        rivet(cv, np.hypot(u - rx, v - ry), rr_)


def build_window():
    F = 768
    M, c = 100, 120
    W = 2 * M + c
    cv = Cv(W, W, M, M, M, M, F, F)
    X, Y = cv.X, cv.Y
    cc = W / 2
    horiz = horiz_of(cv)
    dwin = rrect(X, Y, cc, cc, W / 2 - 7, W / 2 - 7, 18)
    shadow(cv, rrect(X, Y, cc, cc + 2.5, W / 2 - 7, W / 2 - 7, 18), sigma=3.2, strength=0.65)
    depth = -dwin
    wood = wood_color(cv, horiz)
    groove = np.exp(-((depth - 17) / 1.7) ** 2)
    groove2 = np.exp(-((depth - 27.5) / 1.1) ** 2)
    hf = 4.5 * np.sqrt(np.clip(1 - (1 - np.clip(depth / 7, 0, 1)) ** 2, 0, 1)) + 1.0
    hf = hf - 2.4 * groove - 1.4 * groove2
    col = wood * (1 - 0.5 * groove[..., None]) * (1 - 0.35 * groove2[..., None])
    col = col * (0.45 + 0.55 * smooth(0, 2.0, depth))[..., None]
    cv.paint(cov(dwin), col, h=hf, metal=0.04)
    # outer gold rim line
    rim = cov(np.abs(depth - 5.2) - 1.7)
    cv.paint(rim, gold_color(cv, horiz, 1.0), h=hf + 1.1, metal=0.85)
    # wide gold inlay band with rope-like rounded profile
    b = (depth - 37.5) / 4.5
    gband = cov(np.abs(depth - 37.5) - 4.5)
    cv.paint(gband, gold_color(cv, horiz), h=5.5 + 2.4 * np.sqrt(np.clip(1 - b ** 2, 0, 1)), metal=0.9)
    # chamfer going down into the inner area
    ch = cov(np.abs(depth - 49.0) - 6.5)
    t = np.clip((depth - 42.5) / 13.0, 0, 1)
    cv.paint(ch, wood_color(cv, horiz, k=0.7), h=5.0 - 8.0 * t, metal=0.05)
    # leather interior
    inner = cov(56.0 - depth)
    leath = leather_color(cv)
    vig = 0.62 + 0.38 * smooth(56, 130, depth)
    leath = leath * vig[..., None]
    hin = -3.2 + 0.5 * (fbm(X / 2.2, Y / 2.2, 8, 3) - 0.5)
    cv.paint(inner, leath, h=hin, metal=0.0)
    cv.paint(cov(np.abs(depth - 64.0) - 0.9), gold_color(cv, horiz, 0.8), h=-2.4, metal=0.8)
    # corner fittings (mirrored into all four corners)
    corner_plate(cv, dwin)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    img = cv.shade()
    # clean alpha outside window
    finish("window.png", cv, img, (M, M, M, M))


# ---------------------------------------------------------------------------- panel

def build_panel():
    FW, FH = 512, 256
    Ml = Mt = 40
    W, H = 2 * Ml + 100, 2 * Mt + 40
    cv = Cv(W, H, Ml, Mt, Ml, Mt, FW, FH)
    X, Y = cv.X, cv.Y
    horiz = horiz_of(cv)
    dwin = rrect(X, Y, W / 2, H / 2, W / 2 - 4, H / 2 - 4, 10)
    shadow(cv, rrect(X, Y + 1.5, W / 2, H / 2, W / 2 - 4, H / 2 - 4, 10), sigma=2.0, strength=0.55)
    depth = -dwin
    wood = wood_color(cv, horiz, seed=9)
    groove = np.exp(-((depth - 8.0) / 1.0) ** 2)
    hf = 3.0 * np.sqrt(np.clip(1 - (1 - np.clip(depth / 4, 0, 1)) ** 2, 0, 1)) + 0.5 - 1.4 * groove
    col = wood * (1 - 0.45 * groove[..., None]) * (0.5 + 0.5 * smooth(0, 1.4, depth))[..., None]
    cv.paint(cov(dwin), col, h=hf, metal=0.04)
    cv.paint(cov(np.abs(depth - 14.0) - 1.6), gold_color(cv, horiz, 0.95), h=3.2, metal=0.85)
    t = np.clip((depth - 15.6) / 6.5, 0, 1)
    cv.paint(cov(np.abs(depth - 19.0) - 3.6), wood_color(cv, horiz, k=0.65, seed=9), h=3.0 - 5.0 * t, metal=0.0)
    inner = cov(22.4 - depth)
    pan = ramp(fbm(X / 12.0, Y / 12.0, 4, 4) * 0.8 + fbm(X / 1.8, Y / 1.8, 14, 2) * 0.2,
               [(0, C(40, 34, 28)), (0.5, C(50, 43, 35)), (1, C(62, 53, 43))])
    pan = pan * (0.72 + 0.28 * smooth(22, 48, depth))[..., None]
    cv.paint(inner, pan, h=-2.0 + 0.3 * (fbm(X / 2.0, Y / 2.0, 8, 2) - 0.5), metal=0.0)
    # small iron corner brackets
    u, v = cv.u, cv.v
    d_br = np.maximum(np.maximum(rrect(u, v, 17, 17, 17, 17, 6), (u + v - 38) / 1.414), dwin + 0.8)
    shadow(cv, np.maximum(rrect(u - 1, v - 1.6, 17, 17, 17, 17, 6), (u + v - 41) / 1.414), sigma=1.6, strength=0.6)
    h = 3.6 + pill(-d_br / 3.0, 1.6)
    cv.paint(cov(d_br), iron_color(cv), h=h, metal=0.55)
    cv.paint(cov(np.abs(-d_br - 5.2) - 0.9), gold_color(cv, None), h=h + 0.7, metal=0.9)
    rivet(cv, np.hypot(u - 12.5, v - 12.5), 3.2)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("panel.png", cv, cv.shade(), (Ml, Mt, Ml, Mt))


# ---------------------------------------------------------------------------- parchment

def build_parchment():
    F = 512
    M, c = 56, 100
    W = 2 * M + c
    cv = Cv(W, W, M, M, M, M, F, F)
    X, Y, xe, ye = cv.X, cv.Y, cv.xe, cv.ye
    # worn, slightly wobbly outline (constant along stretch axis)
    wob = (fbm(xe / 9.0, ye / 9.0, 41, 4) - 0.5) * 7.0 + (fbm(xe / 2.5, ye / 2.5, 42, 2) - 0.5) * 1.6
    # rect distance in compact space
    dr = rrect(X, Y, W / 2, W / 2, W / 2 - 3, W / 2 - 3, 16) + wob * 0.55
    depth = -dr
    base = ramp(fbm(X / 40.0, Y / 40.0, 43, 4), [(0, C(214, 190, 138)), (0.5, C(228, 208, 158)), (1, C(238, 222, 176))])
    fib = fbm(X / 1.4, Y / 9.0, 44, 3) * 0.5 + fbm(X / 9.0, Y / 1.4, 45, 3) * 0.5
    base = base * (0.96 + 0.08 * fib)[..., None]
    stain = smooth(0.62, 0.78, fbm(xe / 26.0, ye / 26.0, 46, 3)) * smooth(0, 70, 70 - np.minimum(depth, 70))
    base = base * (1 - 0.18 * stain)[..., None]
    burn = (1 - smooth(1.0, M - 8 + 14 * (fbm(xe / 7.0, ye / 7.0, 47, 3) - 0.5), depth)) ** 1.35
    burn = np.clip(burn, 0, 1)
    dark = ramp(1 - burn, [(0, C(30, 16, 8)), (0.45, C(78, 46, 22)), (1, C(150, 100, 52))])
    col = base * (1 - burn[..., None]) + dark * burn[..., None]
    # scorch rim
    rimdark = (1 - smooth(0, 4.0, depth))
    col = col * (1 - 0.55 * rimdark)[..., None]
    h = 0.5 * pill(depth / 10.0, 1.0) + 0.16 * (fbm(X / 7.0, Y / 7.0, 48, 3) - 0.5) + 0.07 * (fbm(X / 1.5, Y / 1.5, 49, 2) - 0.5)
    shadow(cv, rrect(X, Y + 1.0, W / 2, W / 2, W / 2 - 3, W / 2 - 3, 16) + wob * 0.55, sigma=1.6, strength=0.4)
    cv.paint(cov(dr), col, h=h, metal=0.0)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("parchment.png", cv, cv.shade(relief=0.7), (M, M, M, M))


# ---------------------------------------------------------------------------- button

def build_button():
    FW, FH = 384, 128
    Ml, Mt = 56, 46
    W, H = 2 * Ml + 100, 2 * Mt + 40
    cv = Cv(W, H, Ml, Mt, Ml, Mt, FW, FH)
    X, Y, ye = cv.X, cv.Y, cv.ye
    horiz = horiz_of(cv)
    d = rrect(X, Y, W / 2, H / 2, W / 2 - 5, H / 2 - 7, 26)
    shadow(cv, rrect(X, Y + 3.5, W / 2, H / 2, W / 2 - 5, H / 2 - 7, 26), sigma=3.0, strength=0.7)
    depth = -d
    # gold rim with rounded profile, brushed
    gold = gold_color(cv, horiz)
    topl = (1.06 - 0.28 * smooth(0, Mt, ye))
    rimcol = gold * np.clip(topl, 0.7, 1.1)[..., None]
    cv.paint(cov(d), rimcol, h=pill(depth / 9.0, 5.5) + 1.0, metal=0.9)
    # hairline groove in rim
    cv.multiply(np.exp(-((depth - 4.5) / 0.9) ** 2) * 0.0, 1.0)
    # inner face: dark reddish wood, lit from the top (raised plate)
    inner = cov(10.5 - depth)
    face = wood_color(cv, np.ones_like(horiz), stops=[(0, C(44, 24, 17)), (0.5, C(70, 38, 26)), (1, C(98, 56, 36))], seed=15)
    sheen = 1.28 - 0.55 * smooth(10, Mt + 6, ye) + 0.0
    sheen2 = 1.0 - 0.28 * smooth(0, 1, np.clip((Y - (H - Mt - 6)) / 40.0, 0, 1))
    face = face * np.clip(sheen, 0.72, 1.3)[..., None] * sheen2[..., None]
    hin = 1.0 + 4.0 * np.sqrt(np.clip(1 - (1 - np.clip((depth - 10.5) / 7.0, 0, 1)) ** 2, 0, 1))
    cv.paint(inner, face, h=6.0 + 0 * hin - 2.8 * (1 - np.clip((depth - 10.0) / 3.0, 0, 1)), metal=0.1)
    # inner gold hairline
    cv.paint(cov(np.abs(depth - 16.5) - 0.8), gold_color(cv, horiz, 0.8), h=6.6, metal=0.8)
    u, v = cv.u, cv.v
    for (rx, ry) in ((19.5, 19.5),):
        rivet(cv, np.hypot(u - rx, v - ry), 3.4, gold=True)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("button.png", cv, cv.shade(), (Ml, Mt, Ml, Mt))


# ---------------------------------------------------------------------------- slot

def build_slot():
    F = 128
    M, c = 30, 68
    W = 2 * M + c
    cv = Cv(W, W, M, M, M, M, F, F)
    X, Y = cv.X, cv.Y
    d = rrect(X, Y, W / 2, W / 2, W / 2 - 2.5, W / 2 - 2.5, 9)
    shadow(cv, rrect(X, Y + 1.2, W / 2, W / 2, W / 2 - 2.5, W / 2 - 2.5, 9), sigma=1.4, strength=0.6)
    depth = -d
    bronze = ramp(fbm(cv.xe / 20.0, cv.ye / 20.0, 51, 3) * 0.5 + fbm(X / 2.0, Y / 2.0, 52, 2) * 0.5,
                  [(0, C(120, 84, 44)), (0.5, C(176, 132, 70)), (1, C(224, 186, 112))])
    cv.paint(cov(d), bronze * (0.35 + 0.65 * smooth(0, 1.6, depth))[..., None], h=pill(depth / 5.0, 3.6) + 2.0, metal=0.85)
    t = np.clip((depth - 9.0) / 4.0, 0, 1)
    cv.paint(cov(np.abs(depth - 11.5) - 3.0), C(26, 20, 14), h=5.0 - 7.0 * t, metal=0.0)
    inner = cov(14.4 - depth)
    pan = ramp(fbm(X / 10.0, Y / 10.0, 53, 3), [(0, C(32, 28, 24)), (1, C(42, 37, 31))])
    cv.paint(inner, pan, h=-2.0, metal=0.0)
    u, v = cv.u, cv.v
    rivet(cv, np.hypot(u - 7.5, v - 7.5), 2.2, ring=False, gold=True)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("slot.png", cv, cv.shade(), (M, M, M, M))


# ---------------------------------------------------------------------------- tab

def build_tab():
    FW, FH = 320, 128
    Ml, Mt, Mb = 56, 46, 20
    W, H = 2 * Ml + 100, Mt + Mb + 62
    cv = Cv(W, H, Ml, Mt, Ml, Mb, FW, FH)
    X, Y, ye = cv.X, cv.Y, cv.ye
    horiz = horiz_of(cv)
    d0 = rrect(X, Y, W / 2, H / 2 + 40, W / 2 - 4, H / 2 + 40 - 5, 12)
    u = cv.u
    dch = (34 + 5 - (u + (Y - 5))) / 1.414
    d = np.maximum(d0, dch)
    shadow(cv, np.maximum(rrect(X, Y + 2.5, W / 2, H / 2 + 40, W / 2 - 4, H / 2 + 40 - 5, 12),
                          (34 + 5 - (u + (Y - 5 - 2.5))) / 1.414), sigma=2.4, strength=0.6)
    depth = -d
    gold = gold_color(cv, horiz)
    cv.paint(cov(d), gold * (1.05 - 0.2 * smooth(0, 60, ye))[..., None], h=pill(depth / 6.0, 4.0) + 1.0, metal=0.9)
    face = wood_color(cv, horiz_of(cv) | True, stops=[(0, C(36, 25, 17)), (0.5, C(60, 42, 27)), (1, C(88, 62, 38))], seed=19)
    face = face * (1.18 - 0.4 * smooth(7, Mt + 10, ye))[..., None]
    cv.paint(cov(7.6 - depth), face, h=4.6 - 2.4 * (1 - np.clip((depth - 7.0) / 2.5, 0, 1)), metal=0.05)
    cv.paint(cov(np.abs(depth - 13.0) - 0.8), gold_color(cv, horiz, 0.8), h=5.1, metal=0.8)
    for (rx, ry) in ((25.0, 24.0),):
        rivet(cv, np.hypot(u - rx, Y - ry), 3.0, gold=True)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("tab.png", cv, cv.shade(), (Ml, Mt, Ml, Mb))


# ---------------------------------------------------------------------------- banner

def build_banner():
    FW, FH = 768, 160
    Ml, Mt = 130, 80
    W, H = 2 * Ml + 120, 160
    cv = Cv(W, H, Ml, Mt, Ml, H - Mt, FW, FH)
    X, Y, xe = cv.X, cv.Y, cv.xe
    u = cv.u
    # tail (swallowtail, behind the band)
    d_rect = rrect(u, Y, 60, 92, 58, 46, 3)  # u in [2, 118]
    notch = (np.abs(Y - 92) * 34.0 / 46.0 + (u - 2.0) - 34.0) / 1.25
    d_tail = np.maximum(d_rect, -notch)
    shadow(cv, np.maximum(rrect(u, Y - 2.5, 60, 92, 58, 46, 3), -((np.abs(Y - 2.5 - 92) * 34.0 / 46.0 + (u - 2.0) - 34.0) / 1.25)),
           sigma=2.4, strength=0.6)
    cl = ramp(fbm(X / 6.0, Y / 6.0, 61, 3), [(0, C(70, 16, 20)), (1, C(104, 26, 30))])
    cv.paint(cov(d_tail), cl, h=1.5 + pill(-d_tail / 4.0, 1.0), metal=0.0)
    cv.paint(cov(np.abs(-d_tail - 4.0) - 0.8), gold_color(cv, None, 0.7), h=2.4, metal=0.8)
    # fold triangle (dark) under the band end
    tri = np.maximum(np.maximum(62 - u, Y - 142), (u - 62 + (120 - Y)) * 0.0 - 1)  # placeholder, replaced below
    fold = np.maximum(np.maximum(-(u - 62), (Y - 120) * 0 - 1), 0)
    d_fold = np.maximum(np.maximum(62 - u, 120 - Y), ((u - 62) + (Y - 120) - 22) / 1.414) - 0.0
    d_fold = np.maximum(d_fold, -(Y - 120))
    cv.paint(cov(d_fold), C(40, 8, 11), h=2.0, metal=0.0)
    # main band
    d_band = np.maximum(62 - u, np.abs(Y - 72) - 48)
    d_band = np.maximum(d_band, 0) * 0 + d_band  # sharp box
    # round the band end corners a little
    d_band = rrect(u, Y, 62 + 400, 72, 400, 48, 4)
    shadow(cv, rrect(u, Y - 3, 62 + 400, 72, 400, 48, 4), sigma=3.0, strength=0.65)
    depth = -d_band
    wv = fbm(xe / 1.1, Y / 80.0, 62, 2)
    weave = 0.5 + 0.5 * np.sin(Y * 3.4) * 0.5 + 0.25 * np.sin(xe * 3.4)
    cloth = ramp(0.35 + 0.35 * fbm(X / 22.0, Y / 22.0, 63, 3) + 0.08 * weave + 0.06 * wv,
                 [(0, C(92, 20, 26)), (0.5, C(130, 32, 38)), (1, C(168, 48, 52))])
    cloth = cloth * (1.12 - 0.34 * smooth(0, 44, Y - 24 + 0 * Y))[..., None]
    cv.paint(cov(d_band), cloth, h=4.0 + pill(depth / 3.0, 1.5), metal=0.05)
    # gold border of the band with rounded profile
    gb = cov(np.abs(depth - 5.5) - 5.5)
    cv.paint(gb * cov(d_band), gold_color(cv, horiz_of(cv) | True), h=6.0 + 2.2 * np.sqrt(np.clip(1 - ((depth - 5.5) / 5.5) ** 2, 0, 1)), metal=0.9)
    # inner thin gold stitch line
    cv.paint(cov(np.abs(depth - 14.5) - 0.9), gold_color(cv, None, 0.85), h=5.0, metal=0.8)
    # studs at band end
    for ry in (50.0, 94.0):
        rivet(cv, np.hypot(u - 76.0, Y - ry), 4.2, gold=True)
    # small gem at the band end
    gd = np.hypot(u - 94.0, Y - 72.0)
    gem(cv, gd, np.arctan2(Y - 72, u - 94), 9.0, C(26, 120, 70), C(150, 255, 190))
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("banner.png", cv, cv.shade(), (Ml, Mt, Ml, H - Mt))


# ---------------------------------------------------------------------------- divider

def build_divider():
    FW, FH = 768, 48
    Ml = 368
    W, H = 2 * Ml + 32, 48
    cv = Cv(W, H, Ml, 24, Ml, 24, FW, FH)
    X, Y = cv.X, cv.Y
    xc = W / 2
    u = np.minimum(X, W - X)
    gold = gold_color(cv, np.ones(X.shape, bool))
    # main line tapering towards both ends
    wl = 1.2 + 2.2 * smooth(0, 90, u - 10)
    dl = np.abs(Y - 24) - wl
    dl = np.maximum(dl, 10 - u)
    shadow(cv, np.abs(Y - 25.5) - wl, sigma=1.4, strength=0.45)
    prof = np.sqrt(np.clip(1 - ((Y - 24) / np.maximum(wl, 0.1)) ** 2, 0, 1))
    cv.paint(cov(dl), gold, h=1.0 + 2.4 * prof, metal=0.9)
    # end diamonds
    de = (np.abs(u - 8.0) + np.abs(Y - 24)) / 1.0 - 6.0
    de = (np.abs(u - 9.0) + np.abs(Y - 24)) / 1.414 - 4.4
    cv.paint(cov(de), gold, h=3.0 + 2.0 * np.clip(1 - (np.abs(u - 9) + np.abs(Y - 24)) / 6.2, 0, 1), metal=0.9)
    # leaf scroll pairs flanking the centre (inside the fixed margins, mirrored by u)
    uu = xc - np.abs(X - xc)  # distance from centre mirrored -> use x-to-centre
    dxc = np.abs(X - xc)
    for k, (off, ang, ln, wd) in enumerate(((22.0, 0.55, 26.0, 4.6), (30.0, -0.55, 26.0, 4.6), (52.0, 0.35, 20.0, 3.6),
                                              (58.0, -0.35, 20.0, 3.6))):
        dlf, a_, b_ = leaf(dxc, Y, off, 24.0, -ang if ang > 0 else -ang, ln, wd)
        # leaves point away from the centre (increasing dxc)
        dlf, a_, b_ = leaf(dxc, Y, off - 0.0, 24.0 + (3.0 if ang > 0 else -3.0), ang * 0.9, ln, wd)
        cv.paint(cov(dlf), gold_color(cv, None, 0.95), h=3.0 + 1.4 * np.clip(1 - np.abs(b_) / wd, 0, 1), metal=0.9)
    # small dots
    for off in (84.0, 100.0):
        rivet(cv, np.hypot(dxc - off, Y - 24), 2.0, ring=False, gold=True)
    # centre ornament: gold diamond bezel + ruby
    dd = (np.abs(X - xc) * 1.0 + np.abs(Y - 24) * 1.0) / 1.0 - 16.5
    cv.paint(cov(dd * 0.72), gold, h=3.4 + 2.2 * np.clip(1 - (np.abs(X - xc) + np.abs(Y - 24)) / 17.0, 0, 1), metal=0.9)
    dg = (np.abs(X - xc) + np.abs(Y - 24)) * 0.72 - 8.0
    gcol = ramp(1 - np.clip((np.abs(X - xc) + np.abs(Y - 24)) / 11.5, 0, 1), [(0, C(60, 8, 16)), (0.5, C(150, 24, 36)), (1, C(255, 130, 120))])
    cv.paint(cov(dg), gcol, h=5.4 + 2.8 * np.clip(1 - (np.abs(X - xc) + np.abs(Y - 24)) / 11.5, 0, 1), metal=0.6)
    cv.alpha = np.clip(cv.alpha, 0, 1)
    finish("divider.png", cv, cv.shade(), (Ml, 24, Ml, 24))


BUILDERS = {"window": build_window, "panel": build_panel, "parchment": build_parchment, "button": build_button,
            "slot": build_slot, "tab": build_tab, "banner": build_banner, "divider": build_divider}

if __name__ == "__main__":
    names = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    names = names or list(BUILDERS)
    for n in names:
        BUILDERS[n]()
    part = os.path.join(HERE, "slices.json")
    cur = json.load(open(part)) if os.path.exists(part) else {}
    cur.update(SLICES)
    json.dump(cur, open(part, "w"), indent=1)
