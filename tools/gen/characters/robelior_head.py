"""The ONE head of all four Robelior races: a softly rounded block without a nose, and the flat face features that lie on it.

Numbers: head.form in assets/characters/robelior-fit.json (heights over the neck joint, base studs). The form is given in units of the head
HEIGHT scale, so it looks the same on every race although the races scale width, height and depth of the Head part differently: Form(scale=...)
divides that difference out again. This module must not import robelior_human or a race script (they import it).

Use in a race script (b = base rig, r = race rig, f = robelior_human.Frame):
    hd = Form(f.z0, proportion(b, r), lower=1.07, upper=.96)       # lower/upper: mild width factor of the jaw and crown, 1 = plain
    skin, features = face(hd, SKIN, "smirk", brow_col="#5a2a14")   # EXPRESSIONS lists the presets, a dict of the same keys works as well
    kit.put("face", option, "Head", "skin", [skin, neck(hd, SKIN)])
    kit.put("face", option, "Head", "fixed", features)             # more features (tusks, scars, paint): hd.on([...]) lays them on the front
    carry(hd, comps, "B")                                          # ears, hair, beard, headgear modelled on the old block of that corner variant
Everything is built in the base frame, before robelior_human.place() / bake_kit().
"""
import json
import math

import numpy as np

import toy_lib as T
from lowpoly_body import REPO
from toy_lib import A, Block, plate, sweep

HEAD = json.loads((REPO / "assets/characters/robelior-fit.json").read_text(encoding="utf-8"))["head"]
FORM = HEAD["form"]
CHIN, CROWN, EYE = FORM["chin"], FORM["crown"], FORM["eye"]
INK, BROW, WHITE, MOUTH_INSIDE = "#17100e", "#3a1e13", "#f2ece0", "#2a0d12"
OLD_CHIN, OLD_CROWN, OLD_HALF_DEPTH = .07, 1.40, .650     # the squarer block hair, beards and headgear were modelled on (robelior_human.Skull)


def proportion(base, rig):
    """(x, y) scale of the Head part of a race relative to its height scale, both against the base rig."""
    s, o = rig.s["Head"], base.s["Head"]
    k = s[1] / o[1]
    return s[0] / o[0] / k, s[2] / o[2] / k


# ---------------------------------------------------------------- form
class Form:
    def __init__(self, z0, scale=(1.0, 1.0), lower=1.0, upper=1.0):
        self.z0, self.chin, self.crown, self.eye = z0, z0 + CHIN, z0 + CROWN, z0 + EYE
        self.mid, self.half = (CHIN + CROWN) / 2, (CROWN - CHIN) / 2
        self.scale, self.lower, self.upper = A([*scale, 1.0], float), lower, upper
        self.w, self.d, self.r, self.edge, self.pillow = (FORM[k] for k in ("halfWidth", "halfDepth", "cornerRadius", "edgeRadius", "pillow"))

    def inset(self, u):
        """How far the walls stand back at height u from the middle: rounded chin and crown edge plus a slight pillow."""
        u = np.minimum(np.abs(u), self.half)
        t = np.clip((u - (self.half - self.edge)) / self.edge, 0, 1)
        return self.edge * (1 - np.sqrt(1 - t * t)) + self.pillow * (u / self.half) ** 2

    def widen(self, h):
        """Width factor at height h over the neck joint: lower up to the mouth, 1 at the eyes, upper at the crown."""
        a, b, c = CHIN + .28 * 2 * self.half, CHIN + .55 * 2 * self.half, CROWN
        s = lambda p, q: (lambda t: t * t * (3 - 2 * t))(np.clip((h - p) / (q - p), 0, 1))  # noqa: E731
        return self.lower + (1 - self.lower) * s(a, b) + (self.upper - 1) * s(b, c)

    def solid(self, col, m=16, arc=10, flat=12, seg=9):
        b = Block([(self.chin, 0, 0, self.w, self.d, self.r), (self.crown, 0, 0, self.w, self.d, self.r)])
        g = b.solid(col, bevel=self.edge, m=m, arc=arc, flat=flat, seg=seg)

        def shape(v):
            u = (v[:, 2] - self.z0 - self.mid) / self.half
            k = 1 - self.pillow / self.d * u * u
            return np.stack([v[:, 0] * k * self.widen(v[:, 2] - self.z0), v[:, 1] * k, v[:, 2]], 1) / self.scale
        return g.bend(shape)

    def y(self, x, z):
        """Depth of the front at x, z in form units (before the race proportion is divided out)."""
        h = np.asarray(z) - self.z0
        i = self.inset(h - self.mid)
        q = np.clip(np.abs(np.asarray(x)) / self.widen(h) - (self.w - self.r), 0, None)
        r = np.maximum(self.r - i, .02)
        return -(self.d - self.r + np.sqrt(np.clip(r * r - np.minimum(q, r) ** 2, 0, None)))

    def on(self, comps):
        """Lay flat features (front at y = 0, x and z in form units) onto the front of the head."""
        for c in comps:
            c.v[:, 1] += self.y(c.v[:, 0], c.v[:, 2])
            c.v = c.v / self.scale
        return comps


def neck(hd, col):
    """Short stub: starts in the collar and ends inside the chin."""
    return Block([(hd.z0 - .22, 0, .02, .40, .38, .14), (hd.chin + .24, 0, .02, .40, .38, .14)]).solid(col, bevel=.02, m=2)


# ---------------------------------------------------------------- features (form units, front at y = 0)
def eyes(eye, glint=True):
    t = np.linspace(0, 2 * math.pi, 28, endpoint=False)
    p = lambda q: np.sign(q) * np.abs(q) ** .86  # noqa: E731
    out = [plate([np.stack([s * .238 + .078 * p(np.cos(t)), eye + .132 * p(np.sin(t))], 1)], .016, .010, INK) for s in (-1, 1)]
    a = t[::2]
    if glint:
        out += [plate([np.stack([s * .238 + .024 + .024 * np.cos(a), eye + .058 + .030 * np.sin(a)], 1)], .024, .006, WHITE, 1) for s in (-1, 1)]
    return out


def closed_eyes(eye):
    return [sweep([(s * .122, 0, eye - .03), (s * .238, 0, eye + .075), (s * .354, 0, eye - .03)], .021, .020, (0, -1, 0), INK, 8, 14, 2.4, ends=.05) for s in (-1, 1)]


def brow(s, eye, tilt=1.0, lift=0.0, col=BROW):
    """s: side (+1 his left); tilt 1 = angled, 0 = flat; lift raises the whole brow."""
    q = A([(.070, .122), (.088, .222), (.250, .300), (.455, .345), (.472, .248), (.262, .192)])
    q[:, 1] += lift - (1 - tilt) * .21 * (q[:, 0] - .07) / .40
    q[:, 0] *= s
    return plate([[(x, eye + z) for x, z in (q if s > 0 else q[::-1])]], .030, .014, col)


def _mouth(comps):
    for c in comps:
        c.mouth = True                                       # split_mouth() finds them by it
    return comps


def split_mouth(features):
    """(eyes, brows and the rest, mouth) of the feature components of a face."""
    return [c for c in features if not hasattr(c, "mouth")], [c for c in features if hasattr(c, "mouth")]


def mouth(eye, pts):
    """The one mouth line; pts: (x, z below the eye line)."""
    return _mouth([sweep([(x, 0, eye + z) for x, z in pts], .0155, .013, (0, -1, 0), INK, 8, 22, 2.4, ends=.04)])[0]


def mouth_open(eye, w, depth, teeth=True):
    top = eye - .245
    m = [(-w, top), (w, top), (w * .86, top - depth * .55), (w * .55, top - depth * .9), (0, top - depth), (-w * .55, top - depth * .9), (-w * .86, top - depth * .55)]
    out = [plate([m], .030, .012, MOUTH_INSIDE, 1)]
    if teeth:
        out.append(plate([[(-w * .94, top), (w * .94, top), (w * .88, top - depth * .30), (-w * .88, top - depth * .30)]], .046, .010, WHITE, 1))
    return _mouth(out)


def mouth_round(eye, w, depth):
    """Pursed opening for o, u and sch: an upright oval without teeth."""
    t = np.linspace(0, 2 * math.pi, 20, endpoint=False)
    return _mouth([plate([np.stack([w * np.cos(t), eye - .315 + depth / 2 * np.sin(t)], 1)], .030, .012, MOUTH_INSIDE, 1)])


# mouths of a speaking head, the same for every race: at rest the face keeps its own mouth, "closed" is for m, b, p of a face that rests with an open one
TALK = {
    "closed": lambda eye: [mouth(eye, [(-.15, -.300), (-.05, -.306), (.05, -.306), (.15, -.300)])],
    "small": lambda eye: mouth_open(eye, .130, .065),
    "mid": lambda eye: mouth_open(eye, .175, .130),
    "wide": lambda eye: mouth_open(eye, .215, .210),
    "round": lambda eye: mouth_round(eye, .085, .150),
}


def talk(hd):
    """name -> components of every mouth in TALK, laid on the front of the head."""
    return {name: hd.on(fn(hd.eye)) for name, fn in TALK.items()}


# brows: (tilt, lift) for both, or (his right, his left); mouth: line points, or open (half width, depth); closed: laughing eyes; scar: grooves cut into the skin
EXPRESSIONS = {
    "smirk": dict(brows=(1.0, .0), mouth=[(-.225, -.272), (-.125, -.303), (.01, -.314), (.140, -.292), (.240, -.242)]),
    "smile": dict(brows=(.55, .045), open=(.235, .165)),
    "neutral": dict(brows=(.35, -.01), mouth=[(-.17, -.305), (-.05, -.31), (.06, -.31), (.17, -.305)]),
    "scar": dict(brows=((1.0, .0), (1.0, .04)), mouth=[(-.215, -.285), (-.12, -.305), (0, -.31), (.12, -.295), (.215, -.255)],
                 scar=[([(.33, -.09), (.40, -.20), (.47, -.29), (.52, -.37)], .040, .045), ([(.37, -.28), (.50, -.18)], .030, .038)]),
    "laugh": dict(brows=(.45, .060), open=(.27, .25), closed=True),
    "calm": dict(brows=(.78, .0), mouth=[(-.18, -.282), (-.07, -.314), (.07, -.314), (.18, -.282)]),
    "stern": dict(brows=(1.0, .0), mouth=[(-.20, -.32), (-.08, -.29), (.08, -.29), (.20, -.32)]),
}


def carve(c, pts, depth, hw, tone=None):
    """Press a groove along the polyline pts (x, z) into the front of the component (a scar is cut in, never raised)."""
    v = c.v
    d = np.full(len(v), 9.0)
    for a, b in zip(pts[:-1], pts[1:]):
        a, b = A(a, float), A(b, float)
        q = np.stack([v[:, 0], v[:, 2]], 1) - a
        t = np.clip((q @ (b - a)) / max((b - a) @ (b - a), 1e-9), 0, 1)
        d = np.minimum(d, np.linalg.norm(q - t[:, None] * (b - a), axis=1))
    k = np.clip(1 - d / hw, 0, 1) ** 1.5 * (v[:, 1] < -.2)
    v[:, 1] += depth * k
    if tone is not None:
        c.c = np.clip(c.c * (1 - k[:, None] * (1 - A(T.rgb(tone)))), 0, 1)
    return c


def face(hd, skin, expression, brow_col=BROW, scar_tone="#c06a52"):
    """(skin component, feature components) of one face."""
    e = EXPRESSIONS[expression] if isinstance(expression, str) else expression
    eye = hd.eye
    skull = hd.solid(skin, m=38, arc=38, flat=4, seg=8) if e.get("scar") else hd.solid(skin)
    for pts, depth, hw in e.get("scar", ()):
        carve(skull, [(x / hd.scale[0], eye + z) for x, z in pts], depth, hw, scar_tone)
    b = e["brows"] if isinstance(e["brows"][0], tuple) else (e["brows"],) * 2
    feat = closed_eyes(eye) if e.get("closed") else eyes(eye)
    feat += [brow(s, eye, *b[i], brow_col) for i, s in enumerate((-1, 1))]
    feat += mouth_open(eye, *e["open"]) if "open" in e else [mouth(eye, e["mouth"])]
    return skull, hd.on(feat)


# ---------------------------------------------------------------- pieces modelled on the old block
def _outside(q, w, d, half, radius, edge, pillow=0.0):
    """Below zero inside a rounded block about the origin."""
    e = np.abs(q[:, :2]) - (A([w, d]) - radius)
    plan = np.linalg.norm(np.maximum(e, 0), axis=1) + np.minimum(e.max(1), 0) - radius
    u = np.abs(q[:, 2])
    t = np.clip((u - (half - edge)) / edge, 0, 1)
    return np.where(u > half, 1.0, plan + edge * (1 - np.sqrt(1 - t * t)) + pillow * (np.minimum(u, half) / half) ** 2)


def _reach(q, **k):
    """Factor that carries every point along its ray from the block centre onto the block surface."""
    lo, hi = np.zeros(len(q)), 2.0 / np.maximum(np.linalg.norm(q, axis=1), 1e-9)
    for _ in range(44):
        m = (lo + hi) / 2
        inside = _outside(q * m[:, None], **k) < 0
        lo, hi = np.where(inside, m, lo), np.where(inside, hi, m)
    return lo


def carry(hd, comps, corner="B"):
    """Move components from the old head block (corner variant of the fit spec) onto the form, in place: along rays, in proportion inside the
    head and by a constant offset outside, so standoffs stay. Below the chin everything takes the offset of the chin height (long beards and hair
    just move along). Fails if a triangle would turn over."""
    c = HEAD["corner"][corner]
    old_mid, old_half = (OLD_CHIN + OLD_CROWN) / 2, (OLD_CROWN - OLD_CHIN) / 2
    for g in comps:
        t = T.triangles([g])[2]
        before = g.v * hd.scale
        at = g.v - [0, 0, hd.z0 + old_mid]
        at[:, 2] = np.maximum(at[:, 2], -old_half)
        t0 = _reach(at, w=HEAD["halfWidth"], d=OLD_HALF_DEPTH, half=old_half, radius=c["radius"], edge=c["bevel"])
        n = at * hd.scale * [1, 1, hd.half / old_half]
        t1 = _reach(n, w=hd.w, d=hd.d, half=hd.half, radius=hd.r, edge=hd.edge, pillow=hd.pillow)
        q = n * (1 + np.where(t0 >= 1, t1 / np.maximum(t0, 1e-9) - 1, t1 - t0))[:, None]
        x = q[:, 0] / (1 + np.abs(q[:, 0] / (hd.w * 1.06)) ** 8) ** .125             # pieces beside the head move along instead of being stretched
        q[:, 0] += (hd.widen(q[:, 2] + hd.mid) - 1) * x
        after = before + (q - at * hd.scale) + [0, 0, hd.mid - old_mid]
        a, b = (np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]) for p in (before, after))
        real = np.linalg.norm(a, axis=1) > 1e-7
        assert ((a * b).sum(1)[real] > 0).all(), "carry() turned a triangle over"
        g.v = after / hd.scale
    return comps
