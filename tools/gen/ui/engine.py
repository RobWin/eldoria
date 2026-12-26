"""Heightfield painter for ornate UI art. Runs inside Blender's Python (numpy + image IO).

Every asset is designed on a COMPACT canvas (margins + a small middle) and then the middle
is stretched to the final size exactly as a 9-slice would do. Edge textures use clamped
coordinates (xe, ye) so they are constant along the stretch axis.
"""
import math
import sys

import numpy as np

sys.dont_write_bytecode = True
S = 2  # supersampling


def C(r, g, b):
    return np.array([r, g, b], dtype=np.float32) / 255.0


def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def cov(d):
    """Anti-aliased coverage from a signed distance in final px (negative inside)."""
    return np.clip(0.5 - d * S, 0, 1).astype(np.float32)


def blur(a, sigma):
    """Gaussian blur, sigma in supersampled px. Edge replicated."""
    r = int(sigma * 3) + 1
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    out = a
    for ax in (0, 1):
        pad = [(0, 0)] * out.ndim
        pad[ax] = (r, r)
        p = np.pad(out, pad, mode="edge")
        acc = np.zeros_like(out, dtype=np.float32)
        n = out.shape[ax]
        for i, w in enumerate(k):
            sl = [slice(None)] * out.ndim
            sl[ax] = slice(i, i + n)
            acc += w * p[tuple(sl)]
        out = acc
    return out


_tabs = {}


def _tab(seed):
    if seed not in _tabs:
        _tabs[seed] = np.random.default_rng(seed).random((256, 256)).astype(np.float32)
    return _tabs[seed]


def vnoise(x, y, seed=0):
    t = _tab(seed)
    xi = np.floor(x).astype(np.int64)
    yi = np.floor(y).astype(np.int64)
    fx = (x - xi).astype(np.float32)
    fy = (y - yi).astype(np.float32)
    u = fx * fx * (3 - 2 * fx)
    v = fy * fy * (3 - 2 * fy)
    a = t[yi & 255, xi & 255]
    b = t[yi & 255, (xi + 1) & 255]
    c = t[(yi + 1) & 255, xi & 255]
    d = t[(yi + 1) & 255, (xi + 1) & 255]
    return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


def fbm(x, y, seed=0, octaves=4, gain=0.5):
    tot = 0.0
    amp = 1.0
    norm = 0.0
    for o in range(octaves):
        tot = tot + amp * vnoise(x * 2 ** o + 17.3 * o, y * 2 ** o + 9.1 * o, seed + o)
        norm += amp
        amp *= gain
    return tot / norm


def ramp(t, stops):
    t = np.clip(t, 0, 1)
    pos = [s[0] for s in stops]
    out = np.zeros(t.shape + (3,), dtype=np.float32)
    for ch in range(3):
        out[..., ch] = np.interp(t, pos, [s[1][ch] for s in stops])
    return out


# ------------------------------------------------------------------ sdfs (final px units)

def rrect(X, Y, cx, cy, hw, hh, r):
    qx = np.abs(X - cx) - (hw - r)
    qy = np.abs(Y - cy) - (hh - r)
    return np.hypot(np.maximum(qx, 0), np.maximum(qy, 0)) + np.minimum(np.maximum(qx, qy), 0) - r


def circle(X, Y, cx, cy, r):
    return np.hypot(X - cx, Y - cy) - r


def seg_band(X, Y, x0, y0, x1, y1, w):
    px, py = X - x0, Y - y0
    dx, dy = x1 - x0, y1 - y0
    h = np.clip((px * dx + py * dy) / (dx * dx + dy * dy), 0, 1)
    return np.hypot(px - dx * h, py - dy * h) - w


def leaf(X, Y, x0, y0, ang, length, width):
    """Pointed leaf from base (x0,y0) along angle; returns (approx sdf, along 0..1, across)."""
    ca, sa = math.cos(ang), math.sin(ang)
    a = ((X - x0) * ca + (Y - y0) * sa) / length
    b = -(X - x0) * sa + (Y - y0) * ca
    prof = width * np.maximum(np.sin(np.pi * np.clip(a, 0, 1)), 0) ** 0.75
    d = np.maximum(np.abs(b) - prof, np.maximum(-a, a - 1) * length)
    return d, a, b


def dome(r, R, h):
    return h * np.sqrt(np.clip(1 - (r / R) ** 2, 0, 1))


def pill(t, h):
    """Rounded cross-section: t in 0..1 from edge inwards."""
    t = np.clip(t, 0, 1)
    return h * np.sqrt(np.clip(1 - (1 - t) ** 2, 0, 1))


# ------------------------------------------------------------------ canvas

class Cv:
    def __init__(self, W, H, Ml, Mt, Mr, Mb, FW, FH):
        self.W, self.H, self.Ml, self.Mt, self.Mr, self.Mb = W, H, Ml, Mt, Mr, Mb
        self.FW, self.FH = FW, FH
        self.cx, self.cy = W - Ml - Mr, H - Mt - Mb
        ys, xs = np.mgrid[0:int(H * S), 0:int(W * S)]
        self.X = ((xs + 0.5) / S).astype(np.float32)
        self.Y = ((ys + 0.5) / S).astype(np.float32)
        X, Y = self.X, self.Y
        self.xe = np.where(X < Ml, X, np.where(X > W - Mr, X - self.cx, Ml)).astype(np.float32)
        self.ye = np.where(Y < Mt, Y, np.where(Y > H - Mb, Y - self.cy, Mt)).astype(np.float32)
        # mirrored distance from the nearest corner (u,v) for corner ornaments
        self.u = np.minimum(X, W - X)
        self.v = np.minimum(Y, H - Y)
        shp = (int(H * S), int(W * S))
        self.col = np.zeros(shp + (3,), np.float32)
        self.hgt = np.zeros(shp, np.float32)
        self.alpha = np.zeros(shp, np.float32)
        self.metal = np.zeros(shp, np.float32)
        self.dark = np.ones(shp, np.float32)  # extra multiplicative shading (baked)
        self.spec_pow = np.full(shp, 40.0, np.float32)

    def paint(self, m, col, h=None, metal=None, hmode="set"):
        m = np.clip(m, 0, 1).astype(np.float32)
        col = np.asarray(col, np.float32)
        if col.ndim == 1:
            col = col[None, None, :]
        m3 = m[..., None]
        self.col = self.col * (1 - m3) + col * m3
        if h is not None:
            if hmode == "add":
                self.hgt = self.hgt + m * h
            else:
                self.hgt = self.hgt * (1 - m) + h * m
        mt = 0.0 if metal is None else metal
        self.metal = self.metal * (1 - m) + mt * m
        self.alpha = self.alpha + m * (1 - self.alpha)

    def multiply(self, m, factor):
        """Darken/lighten colour only where alpha exists."""
        self.col = self.col * (1 + (factor - 1) * np.clip(m, 0, 1)[..., None])

    def shade(self, relief=1.0, ambient=1.0, spec=0.9):
        Hh = blur(self.hgt, 0.7 * S)
        gy, gx = np.gradient(Hh)
        gx = gx * S * relief
        gy = gy * S * relief
        n = np.stack([-gx, -gy, np.ones_like(gx)], -1)
        n /= np.linalg.norm(n, axis=-1, keepdims=True)
        L = np.array([-0.52, -0.62, 0.58], np.float32)
        L /= np.linalg.norm(L)
        dif = n @ L
        lit = 1 + 1.55 * (dif - L[2])
        lit = np.clip(lit, 0.32, 1.75)
        avg = blur(self.hgt, 5 * S)
        occ = np.clip(1 - 0.075 * np.maximum(avg - self.hgt, 0), 0.45, 1.0)
        occ2 = np.clip(1 - 0.03 * np.maximum(blur(self.hgt, 14 * S) - self.hgt, 0), 0.6, 1.0)
        rgb = self.col * (lit * occ * occ2 * self.dark * ambient)[..., None]
        hv = np.array([-0.52, -0.62, 1.58], np.float32)
        hv /= np.linalg.norm(hv)
        sp = np.clip(n @ hv, 0, 1) ** self.spec_pow
        rgb = rgb + (sp * self.metal * spec)[..., None] * np.array([1.0, 0.92, 0.75], np.float32)
        rgb = np.clip(rgb, 0, 1)
        a = np.clip(self.alpha, 0, 1)
        return np.nan_to_num(np.concatenate([rgb, a[..., None]], -1))


def stretch_axis(a, axis, M0, M1, comp, final):
    """Resample along axis so that [M0, comp-M1] is stretched to [M0, final-M1] (supersampled px)."""
    if comp == final:
        return a
    c0, c1 = M0 * S, (comp - M1) * S
    f1 = (final - M1) * S
    n = int(final * S)
    x = np.arange(n) + 0.5
    src = np.where(x < M0 * S, x, np.where(x >= f1, x - f1 + c1, c0 + (x - c0) * (c1 - c0) / (f1 - c0))) - 0.5
    src = np.clip(src, 0, a.shape[axis] - 1)
    i0 = np.floor(src).astype(int)
    i1 = np.minimum(i0 + 1, a.shape[axis] - 1)
    f = (src - i0).astype(np.float32)
    shp = [1] * a.ndim
    shp[axis] = n
    f = f.reshape(shp)
    return np.take(a, i0, axis=axis) * (1 - f) + np.take(a, i1, axis=axis) * f


def stretch(cv, img, FW=None, FH=None):
    FW = FW or cv.FW
    FH = FH or cv.FH
    pm = img.copy()
    pm[..., :3] *= pm[..., 3:4]
    pm = stretch_axis(pm, 1, cv.Ml, cv.Mr, cv.W, FW)
    pm = stretch_axis(pm, 0, cv.Mt, cv.Mb, cv.H, FH)
    al = pm[..., 3:4]
    rgb = np.where(al > 1e-5, pm[..., :3] / np.maximum(al, 1e-5), 0)
    return np.concatenate([rgb, al], -1)


# ------------------------------------------------------------------ materials / motifs

GOLD = [(0.0, C(104, 70, 26)), (0.35, C(176, 134, 52)), (0.65, C(214, 176, 84)), (1.0, C(245, 218, 138))]
IRON = [(0.0, C(36, 38, 44)), (0.5, C(66, 68, 76)), (1.0, C(104, 106, 114))]
WOOD = [(0.0, C(38, 25, 16)), (0.4, C(74, 48, 29)), (0.75, C(104, 70, 42)), (1.0, C(134, 94, 56))]
LEATHER = [(0.0, C(27, 22, 18)), (0.5, C(37, 31, 25)), (1.0, C(50, 42, 34))]


def wood_color(cv, horiz, stops=WOOD, seed=3, k=1.0):
    """Wood grain; `horiz` bool array picks grain direction (mitred frame)."""
    X, Y, xe, ye = cv.X, cv.Y, cv.xe, cv.ye
    pa = np.where(horiz, xe, X)
    pp = np.where(horiz, Y, ye)
    # along/perp swapped so that grain lines run along the band
    wob = fbm(pa / 140.0, pp / 16.0, seed, 3)
    stripes = 0.5 + 0.5 * np.sin(pp * 0.62 + wob * 11.0)
    fine = fbm(pa / 30.0, pp / 1.3, seed + 7, 3)
    g = 0.26 * stripes + 0.46 * fine + 0.28 * wob
    g = np.clip((g - 0.28) * 1.7, 0, 1)
    return ramp(g, stops) * k


def gold_color(cv, horiz=None, k=1.0, seed=11):
    X, Y, xe, ye = cv.X, cv.Y, cv.xe, cv.ye
    if horiz is None:
        g = fbm(X / 3.0, Y / 3.0, seed, 3)
    else:
        pa = np.where(horiz, xe, X)
        pp = np.where(horiz, Y, ye)
        g = fbm(pa / 60.0, pp / 1.1, seed, 3)
    return ramp(0.18 + 0.62 * g, GOLD) * k


def iron_color(cv, seed=21):
    g = fbm(cv.X / 4.0, cv.Y / 4.0, seed, 4)
    return ramp(g, IRON)


def leather_color(cv, seed=5, k=1.0):
    g = fbm(cv.X / 14.0, cv.Y / 14.0, seed, 4) * 0.7 + fbm(cv.X / 1.7, cv.Y / 1.7, seed + 9, 2) * 0.3
    return ramp(g, LEATHER) * k


def shadow(cv, d_mask_sdf, dx=0.0, dy=2.0, sigma=3.0, strength=0.5):
    """Soft black drop shadow from an sdf shifted by (dx, dy)."""
    m = blur(cov(d_mask_sdf), sigma * S) * strength
    cv.paint(m, (0, 0, 0))


def rivet(cv, d_center, r, cap=C(120, 120, 130), ring=True, gold=False):
    """d_center = hypot distance field to the rivet centre. Dome head with dark seat."""
    if ring:
        cv.paint(cov(d_center - r - 1.6), C(14, 11, 9), h=cv.hgt, metal=0.0)
    col = gold_color(cv, None, 1.0) if gold else cap
    h = cv.hgt + 1.0 + dome(np.maximum(d_center, 0), r, r * 0.9)
    cv.paint(cov(d_center - r), col, h=h, metal=0.9)


def gem(cv, d_center, ang, r, base, hi, bezel=True, facets=8):
    """Faceted cabochon gem with gold bezel. d_center: distance field; ang: polar angle array."""
    if bezel:
        rim = cov(d_center - (r + 3.4))
        cv.paint(rim, gold_color(cv, None), h=cv.hgt + 1.0 + 2.0 * pill((r + 3.4 - d_center) / 3.4, 1.0), metal=0.9)
    t = np.clip(d_center / r, 0, 1)
    h = cv.hgt + 1.0 + 3.2 * np.sqrt(np.clip(1 - t ** 2, 0, 1)) + 0.5 * np.cos(facets * ang) * t
    # colour: dark rim -> rich centre with highlight
    col = ramp(1 - t * 0.9, [(0, base * 0.35), (0.5, base), (1, hi)])
    cv.paint(cov(d_center - r), col, h=h, metal=0.55)
