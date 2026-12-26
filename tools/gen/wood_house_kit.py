"""env-woodhouse-*: six poor wooden houses as game modules, with separate door and shutter leaves and hay props.

Design: tools/gen/wood_house_concept.py (owner approved). Straw and hay everywhere: four houses are thatched, one has a sod roof, one shingles.
Frame: studs, x right, y into the house, z up, front (door) = -y, ground z = 0, pivot = middle of the plot (at most 29.5 x 25, the
log-house slot of tools/studio/vr_settlement_data.luau). Leaves are own ids: pivot = hinge (docs/OPENABLES.md), placed by the generated
data table tools/studio/vr_woodhouse_data.luau (footprint, door point, hinges, HingeSign, colliders, wall/floor/roof boxes, chest spot).

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/wood_house_kit.py -- \
      [--only house-a,door-raw] [--check] [--views [house-a,...]] [--draft]
--check runs the geometry checks and writes nothing; --views only renders assembled previews from the saved .blend files.
A full build (no --only) also writes the data table.
"""
from __future__ import annotations

import json
import math
import random
import sys
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import ironpeak_mesh as IM  # noqa: E402
import wood_house_geo as G  # noqa: E402

L, V = IM.L, Vector
PREFIX = "env-woodhouse-"
GEN = "tools/gen/wood_house_kit.py"
DATA = IM.REPO / "tools/studio/vr_woodhouse_data.luau"
PREVIEWS = IM.REPO / "assets/previews/wood-kit"
SLOT = (29.5, 25.0)
FLOOR = 0.5                                  # walking surface above the ground (or above the deck datum)
DOOR_W, DOOR_TOP = 9.0, 11.9                 # clear opening 9.0 x 11.4 above the floor (needs 8 x 11)
LEAF_W, LEAF_H = 8.86, 11.25
WIN_W, WIN_Z0, WIN_Z1 = 4.0, 6.2, 10.1       # every window has the same size, so the shutters fit everywhere
SHUT_W, SHUT_H = 1.94, 3.8
BARN_W, BARN_TOP, BARN_LEAF_H = 12.0, 12.9, 12.25


def T(x=0, y=0, z=0, rz=0.0):
    return Matrix.Translation((x, y, z)) @ Matrix.Rotation(math.radians(rz), 4, "Z")


class House(G.Model):
    """Model plus the data the game needs: collision boxes, openables and points."""

    def __init__(self, seed):
        super().__init__(seed)
        self.boxes, self.openables, self.walls = [], [], []
        self.door = self.chest = None
        self.interior = None

    # ---- data
    def col(self, name, c, size, rx=0.0):
        """Collision box in the current frame; rx = tilt about the local x axis (degrees)."""
        m = self.M @ Matrix.Translation(c) @ Matrix.Rotation(math.radians(rx), 4, "X")
        self.boxes.append(dict(name=name, m=m, size=V(size)))

    def col_wall(self, name, along, fixed, a0, a1, z0, z1, thick, holes=()):
        """Wall boxes around the openings; along = 'x' or 'y'; holes = [(a0, a1, z0, z1)]."""
        xs = sorted({a0, a1} | {min(a1, max(a0, q)) for h in holes for q in h[:2]})
        i = 0
        for a, b in zip(xs, xs[1:]):
            if b - a < 0.05:
                continue
            segs = [(z0, z1)]
            for h in holes:
                if h[0] < (a + b) / 2 < h[1]:
                    segs = [s for p, q in segs for s in ((p, min(q, h[2])), (max(p, h[3]), q)) if s[1] - s[0] > 0.05]
            for p, q in segs:
                i += 1
                c, s = ((a + b) / 2, fixed), (b - a, thick)
                self.col(f"{name} {i}", (*(c if along == "x" else c[::-1]), (p + q) / 2), (*(s if along == "x" else s[::-1]), q - p))

    def shift(self, d):
        super().shift(d)
        t = Matrix.Translation(d)
        for b in self.boxes:
            b["m"] = t @ b["m"]
        for o in self.openables:
            o["collider"]["m"] = t @ o["collider"]["m"]
            for f in o["leaves"]:
                f["at"] = f["at"] + V(d)
        self.door, self.chest = self.door + V(d), self.chest + V(d)
        for w in self.walls:
            w["off"] = w["off"] + V(d)

    def wall_note(self, along, fixed, a0, a1, z0, z1, holes=(), w=1.4):
        """Remember a board wall (planks 'walls') for the see-through ray check; coordinates in the current frame (translation only)."""
        n = max(1, round((a1 - a0) / w))
        self.walls.append(dict(along=along, fixed=fixed, a0=a0, a1=a1, z0=z0, z1=z1, holes=list(holes), joints=[a0 + (a1 - a0) * i / n for i in range(1, n)], off=V(self.M.translation)))

    # ---- openables (all in the unrotated house frame)
    def _open(self, kind, label, leaves, c, size, angle, seconds=0.5):
        k = sum(o["kind"] == kind for o in self.openables) + 1
        self.openables.append(dict(kind=kind, id=f"{kind}-{k}", label=label, angle=angle, seconds=seconds, leaves=leaves,
                                   collider=dict(name="Collider", m=Matrix.Translation(c), size=V(size))))

    def door_leaf(self, asset, x0, y, z, inward=False, h=LEAF_H, kind="door", label="Door", w=DOOR_W):
        self._open(kind, label, [dict(asset=asset, at=V((x0 + 0.07, y, z)), axis="up", sign=1 if inward else -1)],
                   (x0 + w / 2, y, z + h / 2), (w, 0.8, h), 90 if inward else 100)

    def shutters(self, color, x0, y, z0=WIN_Z0, floor=0.0):
        z = z0 + 0.05 + floor
        self._open("shutter", "Shutters", [dict(asset=f"shutter-{color}-l", at=V((x0 + 0.04, y, z)), axis="up", sign=-1),
                                            dict(asset=f"shutter-{color}-r", at=V((x0 + WIN_W - 0.04, y, z)), axis="up", sign=1)],
                   (x0 + WIN_W / 2, y, z + SHUT_H / 2), (WIN_W, 0.6, SHUT_H), 150)

    def flap(self, color, x0, y, z1=WIN_Z1, back=False):
        """Top-hung flap; on the back wall (outside = +y) the leaf is turned by 180 degrees."""
        self._open("flap", "Shutter", [dict(asset=f"flap-{color}", at=V((x0 + WIN_W / 2, y, z1 - 0.05)), axis="top", sign=-1, turn=180.0 if back else 0.0)],
                   (x0 + WIN_W / 2, y, z1 - 0.05 - SHUT_H / 2), (WIN_W, 0.6, SHUT_H), 65)

    # ------------------------------------------------------------ shared building parts
    def planks(self, name, x0, x1, y0, y1, z0, z1, axis, surf, w=1.4, gap=0.05, jit=0.03, holes=(), alt=None, altp=0.0, post=0.6):
        """Row of boards. axis 'x'/'y' = boards run up (z) and are set side by side along x/y; 'floor' = boards run along y, side by side along x."""
        a0, a1 = (y0, y1) if axis == "y" else (x0, x1)
        n = max(1, round((a1 - a0) / w))
        for i in range(n):
            a, b = a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1) / n
            s = self.rng.choice(alt) if alt and self.rng.random() < altp else surf
            if axis == "floor":
                self.box(name, s, ((a + b) / 2, (y0 + y1) / 2, (z0 + z1) / 2), (b - a - gap, y1 - y0, z1 - z0), jit=jit, grain=1)
                continue
            segs = [(z0, z1)]
            for h in holes:
                if h[0] < b - 0.05 and h[1] > a + 0.05:
                    segs = [q for p, t in segs for q in ((p, min(t, h[2])), (max(p, h[3]), t)) if q[1] - q[0] > 0.3]
            for p, t in segs:
                if axis == "x":
                    self.box(name, s, ((a + b) / 2, (y0 + y1) / 2 + self.u(-.03, .03), (p + t) / 2), (b - a - gap, y1 - y0, t - p), rot=(0, self.u(-.006, .006), 0), jit=jit, grain=2)
                else:
                    self.box(name, s, ((x0 + x1) / 2 + self.u(-.03, .03), (a + b) / 2, (p + t) / 2), (x1 - x0, b - a - gap, t - p), rot=(self.u(-.006, .006), 0, 0), jit=jit, grain=2)
            if axis == "x":                                          # the part of a board beside an opening stays (own generator: the other draws do not move)
                saved, self.rng = self.rng, random.Random(round(a * 1000) * 7919 + round(y0 * 100) * 31 + round(z0 * 10))
                for h in holes:
                    pz0, pz1 = max(z0, h[2]), min(z1, h[3])
                    if h[0] < b - 0.05 and h[1] > a + 0.05 and pz1 - pz0 > 0.1:
                        for pa, pb in ((a, min(b, h[0])), (max(a, h[1]), b)):
                            if pb - pa <= post:                      # a sliver the opening posts cover
                                continue
                            pa, pb = pa + (gap / 2 if pa == a else 0.0), pb - (gap / 2 if pb == b else 0.0)
                            self.box(name, s, ((pa + pb) / 2, (y0 + y1) / 2 + self.u(-.03, .03), (pz0 + pz1) / 2), (pb - pa, y1 - y0, pz1 - pz0), rot=(0, self.u(-.006, .006), 0), jit=jit, grain=2)
                self.rng = saved

    def opening(self, name, x0, x1, z0, z1, y, deep, surf="raw", door=False, post=0.8):
        """Posts, lintel and sill around an opening; the clear opening stays exactly x0..x1, z0..z1."""
        for x, s in ((x0, -1), (x1, 1)):
            self.box(name, surf, (x + s * post / 2, y, (z0 + z1) / 2 + (0 if door else 0.02)), (post, deep, z1 - z0 + (0 if door else 0.04)))
        self.box(name, surf, ((x0 + x1) / 2, y, z1 + 0.5), (x1 - x0 + 2 * post + 0.8, deep + 0.16, 1.0), jit=0.02)
        if deep >= 2:                                              # log walls: boards close the gap to the next log above and below
            w, c = x1 - x0 + 2 * post, (x0 + x1) / 2
            self.box(name, surf, (c, y * 0.99, z1 + 1.5), (w, 0.9, 1.3))
            if not door:
                self.box(name, surf, (c, y * 0.99, z0 - 1.1), (w, 0.9, 1.5))
        if door:
            self.box(name, "weath" if G.SURF[surf][0] == "bt" else surf, ((x0 + x1) / 2, y, z0 - 0.22), (x1 - x0 + 2 * post, deep + 0.3, 0.44))
        else:
            self.box(name, surf, ((x0 + x1) / 2, y, z0 - 0.2), (x1 - x0 + 2 * post + 0.3, deep + 0.7, 0.4), jit=0.02)

    def log_shell(self, W, D, K, r, surf, front=(), back=(), left=(), right=(), rise=0.0, part="logs"):
        """Saddle-notched walls of round logs, side walls half a course higher. Openings [(a0, a1, z0, z1)] along x (front/back) or y (sides)."""
        s, ext = 1.82 * r, 1.3 * r
        He = 2 * r + (K - 1) * s

        def run(wall, a0, a1, z):
            iv = [(a0, a1)]
            for h in wall:
                if z - 0.62 * r < h[3] and z + 0.62 * r > h[2]:
                    iv = [q for p, t in iv for q in ((p, min(t, h[0] - 0.05)), (max(p, h[1] + 0.05), t)) if q[1] - q[0] > 0.4]
            return iv
        for k in range(K):
            for wall, y in ((front, -D / 2), (back, D / 2)):
                for p, q in run(wall, -W / 2 - ext, W / 2 + ext, r + k * s):
                    self.log(part, surf, (p, y, r + k * s), (q, y, r + k * s), r * self.u(0.97, 1.03))
        zs, k = [], 0
        while True:
            z = r + s / 2 + k * s
            hl = D / 2 + ext if k < K - 1 else D / 2 * (1 - (z + r * 0.75 - He) / rise) - 0.2 if rise else 0
            if hl < 1.0:
                break
            zs.append((z, hl))
            k += 1
        for wall, x in ((left, -W / 2), (right, W / 2)):
            self.box(part, surf, (x, 0, (s / 2 + 0.3) / 2), (1.7 * r, D - 1.2 * r, s / 2 + 0.3)) if not any(h[2] < 1 for h in wall) else None
            for z, hl in zs:
                for p, q in run(wall, -hl, hl, z):
                    self.log(part, surf, (x, p, z), (x, q, z), r * self.u(0.97, 1.03))
        if rise:                                                 # boards behind the gable logs: no light between log ends and roof
            def slope(y):
                return He + (rise + 0.4) * (1 - abs(y) / (D / 2))
            for wall, x in ((left, -W / 2), (right, W / 2)):
                hole = next((q for q in wall if q[2] > He), None)
                tris = [((-D / 2, He), (D / 2, He), (0, slope(0)))]
                if hole:
                    c, y = D / 2 * (1 - (hole[3] - 0.1 - He) / (rise + 0.4)), max(abs(hole[0]), abs(hole[1])) - 0.1
                    tris = [((-D / 2, He), (-y, He), (-y, slope(y))), ((D / 2, He), (y, He), (y, slope(y))), ((-c, slope(c)), (c, slope(c)), (0, slope(0)))]
                for t in tris:
                    for sg in (-1, 1):
                        self.poly(part, surf, [(x + sg * 0.25, *q) for q in t], (sg, 0, 0), (0, 1, 0))
        self.col_wall("wall front", "x", -D / 2, -W / 2 - r, W / 2 + r, 0, He, 2 * r, front)
        self.col_wall("wall back", "x", D / 2, -W / 2 - r, W / 2 + r, 0, He, 2 * r, back)
        for nm, wall, x in (("wall left", left, -W / 2), ("wall right", right, W / 2)):
            self.col_wall(nm, "y", x, -D / 2 + r, D / 2 - r, 0, He, 2 * r, wall)
        self.col_gables(W, D, He, rise, 2 * r)
        return He

    def col_gables(self, W, D, He, rise, thick):
        for x, nm in ((-W / 2, "gable left"), (W / 2, "gable right")):
            for i in range(2):
                hw = D / 2 * (1 - (i + 0.5) / 2.4)
                self.col(f"{nm} {i + 1}", (x, 0, He + rise * (i + 0.5) / 2.4), (thick, 2 * hw, rise / 2.4))

    def roof(self, W, D, z, rise, ov, ovx, kind, courses=6, rafter="raw", shingle=("weath", "weath", "raw")):
        """Gable roof, ridge along x. z = height of the roof plane above the wall line."""
        th = math.atan2(rise, D / 2)
        ln = (D / 2 + ov) / math.cos(th)
        Wp, ze = W + 2 * ovx, z - rise * ov / (D / 2)
        for sg in (-1, 1):
            m = T(0, 0, 0, 0 if sg < 0 else 180) @ Matrix.Translation((-Wp / 2, -(D / 2 + ov), ze)) @ Matrix.Rotation(th, 4, "X")
            with self.at(m):
                k = max(3, round(Wp / 3.4))
                for i in range(k + 1):                                         # pole rafters
                    x = 0.35 + (Wp - 0.7) * i / k
                    self.log("rafters", rafter, (x, 0.35, -0.3), (x, ln - 0.15, -0.3), 0.27, n=6, bow=0.0, caps=(True, False))
                for y in (ln * 0.36, ln * 0.7):                                # laths under the cover
                    self.box("rafters", rafter, (Wp / 2, y, -0.09), (Wp - 0.3, 0.4, 0.14), skip="Z")
                under = {"thatch": "thatch", "darkthatch": "darkthatch"}.get(kind, "weathtile")
                if kind in ("thatch", "darkthatch"):
                    self.sheet("roof", under, (0.02, -0.25, 0), (1, 0, 0), (0, 1, 0), Wp - 0.04, ln + 0.2, (0, 0, -1))
                    self.thatch("roof", kind, Wp, ln, courses)
                elif kind == "shingle":
                    self.box("roof", "weath", (Wp / 2, ln / 2, 0.1), (Wp - 0.1, ln, 0.2), skip="zZ")
                    self.sheet("roof", under, (0.05, 0, 0), (1, 0, 0), (0, 1, 0), Wp - 0.1, ln, (0, 0, -1))
                    self.shingles(Wp, ln, shingle)
                elif kind == "sod":
                    self.sheet("rafters", under, (0.05, 0, 0), (1, 0, 0), (0, 1, 0), Wp - 0.1, ln, (0, 0, -1))
                    self.sod(Wp, ln)
                self.col("roof front" if sg < 0 else "roof back", (Wp / 2, ln / 2, 0.45), (Wp, ln, 0.9))
        with self.at(Matrix.Translation((0, 0, z + rise))):
            if kind in ("thatch", "darkthatch"):
                self.ridge("roof", kind, Wp + 0.1, th, spar="raw" if kind == "darkthatch" else "oakdark")
            elif kind == "shingle":
                for sg in (-1, 1):
                    self.box("roof", "raw", (0, sg * 0.62, 0.12), (Wp + 0.2, 1.7, 0.26), rot=(-sg * th, 0, 0), jit=0.03)
            else:
                self.log("rafters", "raw", (-Wp / 2 - 0.2, 0, 1.0), (Wp / 2 + 0.2, 0, 1.0), 0.8)
        self.log("rafters", rafter, (-Wp / 2 + 0.1, 0, z + rise - 0.75), (Wp / 2 - 0.1, 0, z + rise - 0.75), 0.36, n=8)
        return z + rise

    def shingles(self, W, ln, pals):
        """Fresh split shakes: overlapping rows, every shake a wedge with a visible lower edge."""
        rows = max(6, round(ln / 1.45))
        for r in range(rows):
            y0, y1 = ln * r / rows - (0.35 if r == 0 else 0), min(ln, ln * (r + 1) / rows + 0.35)
            x = -self.u(0.0, 0.5)
            while x < W - 0.05:
                w = self.u(1.0, 1.65)
                a, b = max(0.0, x), min(W, x + w)
                if W - b < 0.5:
                    b = W
                if b - a > 0.3:
                    lo, h = y0 + self.u(-0.16, 0.14), 0.62 + self.u(-0.07, 0.08)
                    s = self.rng.choice(pals)
                    A, B, C, D_ = V((a + .03, lo, h)), V((b - .03, lo, h)), V((b - .03, y1, 0.25)), V((a + .03, y1, 0.25))
                    rect = self.rng.choice(G.SURF[s][1])
                    self.poly("roof", s, [A, B, C, D_], (0, 0, 1), (0, 1, 0), rect)
                    f = V((0, 0, -0.34))
                    self.poly("roof", s, [A + f, B + f, B, A], (0, -1, 0), (0, 0, 1), rect)
                    self.poly("roof", s, [A + f, A, D_], (-1, 0, 0), (0, 1, 0), rect)
                    self.poly("roof", s, [B + f, B, C], (1, 0, 0), (0, 1, 0), rect)
                x = b if b == W else x + w

    def sod(self, W, ln):
        """Grass roof: soft turf with a thick edge, held by an eave log and edge boards."""
        nx, ny = round(W / 1.5), round(ln / 1.5)
        p = self.part("roof", "moss")
        ids = {}
        ph = self.u(0, 9)

        def pt(i, j):
            x, y = W * i / nx, ln * j / ny
            e = min(i, nx - i, j + 0.4)
            return V((x, y, (0.75 if e < 0.5 else 1.12) + 0.42 * IM.fbm(x * 0.28 + ph, y * 0.28, ph, 5, 3)))
        for surf in ("moss", "grass"):
            x0, y0, _a, _b = G.SURF[surf][1][0]
            for i in range(nx):
                for j in range(ny):
                    v = IM.fbm(W * i / nx * 0.16 + 3 * ph, ln * j / ny * 0.16, 2.0, 11, 2)
                    if (v > 0.34) != (surf == "grass"):
                        continue
                    q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                    for c in q:
                        if c not in ids:
                            ids[c] = self.vert(p, pt(*c))
                    bx, by = (i % 9) * 24, (j % 9) * 24
                    self.face(p, [ids[c] for c in q], [(x0 + bx + a, y0 + 240 - by - b) for a, b in ((0, 0), (24, 0), (24, 24), (0, 24))])
        for i in range(nx):
            a, b = pt(i, 0), pt(i + 1, 0)
            self.poly("roof", "moss", [V((a.x, 0, 0)), V((b.x, 0, 0)), b, a], (0, -1, 0))
        for i, sg in ((0, -1), (nx, 1)):
            for j in range(ny):
                a, b = pt(i, j), pt(i, j + 1)
                self.poly("roof", "moss", [V((a.x, a.y, 0)), V((b.x, b.y, 0)), b, a], (sg, 0, 0))
        self.log("rafters", "raw", (-0.25, -0.15, 0.5), (W + 0.25, -0.15, 0.5), 0.55)
        for x in (-0.14, W + 0.14):
            self.box("rafters", "weath", (x, ln / 2, 0.45), (0.28, ln - 0.3, 1.5), jit=0.02)
        self.straws("foliage", "moss", [(self.u(0.6, W - 0.6), self.u(0.4, ln - 0.8), 0.95) for _ in range(150)], (0.6, 1.35), 0.09, n=2)

    def gable_boards(self, W, D, z, rise, surf, thick, alt=None):
        """Upright boards in both gables, cut to the slope."""
        for sx in (-1, 1):
            n = round(D / 1.5)
            for i in range(n):
                a, b = -D / 2 + D * i / n, -D / 2 + D * (i + 1) / n
                h = lambda y: rise * (1 - abs(y) / (D / 2)) - 0.05  # noqa: E731
                if max(h(a), h(b)) < 0.2:
                    continue
                s = self.rng.choice(alt) if alt and self.rng.random() < 0.3 else surf
                x, t = sx * W / 2 + self.u(-.03, .03), thick / 2
                ha, hb = max(0.0, h(a)), max(0.0, h(b))
                rect = self.rng.choice(G.SURF[s][1])
                for sg in (-1, 1):
                    self.poly("walls", s, [(x + sg * t, a + .02, z), (x + sg * t, b - .02, z), (x + sg * t, b - .02, z + hb), (x + sg * t, a + .02, z + ha)][: 4], (sg, 0, 0), (0, 0, 1), rect)

    # ------------------------------------------------------------ interior
    def bed(self, x, y, z, rz=0.0):
        """Straw bed 6.4 x 3.1, head at -x."""
        with self.at(T(x, y, z, rz)):
            for sx in (-1, 1):
                for sy in (-1, 1):
                    self.log("furniture", "raw", (sx * 3.05, sy * 1.45, 0), (sx * 3.05, sy * 1.45, 2.5 if sx < 0 else 1.7), 0.2, n=8, bow=0)
                self.box("furniture", "raw", (sx * 3.05, 0, 1.25 if sx > 0 else 1.65), (0.22, 2.7, 0.7 if sx > 0 else 1.3))
            for sy in (-1, 1):
                self.box("furniture", "weath", (0, sy * 1.45, 0.95), (5.9, 0.22, 0.65), jit=0.02)
            self.box("furniture", "weath", (0, 0, 0.75), (5.9, 2.7, 0.12), skip="z")
            self.mound("straw", "hay", (0, 0, 0.82), 3.15, 1.5, 0.75, n=16, edge=0.25, seed=x)
            self.box("furniture", "hide", (0.9, 0, 1.5), (3.0, 2.7, 0.16), rot=(0, 0.05, 0.03), jit=0.09)
            self.box("straw", "hay", (-2.2, 0, 1.55), (1.0, 2.1, 0.5), jit=0.08)
            self.col("bed", (0, 0, 0.8), (6.4, 3.1, 1.6))

    def table(self, x, y, z, rz=0.0, w=4.2):
        with self.at(T(x, y, z, rz)):
            for i in range(3):
                self.box("furniture", "raw", (0, -0.85 + i * 0.85, 2.65), (w + self.u(-.2, .2), 0.8, 0.22), jit=0.02)
            for sx in (-1, 1):
                for sy in (-1, 1):
                    self.log("furniture", "raw", (sx * (w / 2 - 0.5), sy * 0.95, 0), (sx * (w / 2 - 0.6), sy * 0.6, 2.55), 0.15, n=6, bow=0, caps=(False, False))
            self.lathe("furniture", "raw", (0.6, 0.2, 2.76), [(0, 0.2), (0.22, 0.42), (0.26, 0.4)], n=10)
            self.lathe("furniture", "iron", (-0.9, -0.3, 2.76), [(0, 0.2), (0.5, 0.22), (0.55, 0.16)], n=8)
            self.col("table", (0, 0, 1.4), (w, 2.6, 2.8))

    def stool(self, x, y, z):
        self.lathe("furniture", "bark", (x, y, z), [(0, 0.72), (0.4, 0.66), (1.5, 0.64)], n=12, jit=0.05, capsurf="raw", caps=(False, True))

    def fire(self, x, y, z):
        self.box("furniture", "ember", (x, y, z + 0.12), (1.3, 1.1, 0.2), jit=0.12, skip="z")
        for a in (0.3, 1.5, 2.5):
            d = V((math.cos(a), math.sin(a), 0)) * 0.95
            self.log("furniture", "bark", V((x, y, z + 0.32)) - d, V((x, y, z + 0.45)) + d, 0.17, n=7, bow=0)

    def fire_ring(self, x, y, z, r=1.9):
        n = 9
        self.lathe("hearth", "rock", (x, y, z), [(0, r * 0.92), (0.1, r * 0.9)], n=12, caps=(False, True))
        for i in range(n):
            a = math.tau * i / n
            self.box("hearth", "rock", (x + math.cos(a) * r, y + math.sin(a) * r, z + 0.38), (0.95, 1.15, 0.8), rot=(self.u(-.1, .1), self.u(-.1, .1), a + self.u(-.2, .2)), jit=0.13, skip="z")
        self.fire(x, y, z + 0.1)
        for sx in (-1, 1):                                                       # pot on a spit
            self.log("furniture", "raw", (x + sx * 1.75, y, z), (x + sx * 1.6, y, z + 3.4), 0.12, n=6, bow=0, caps=(False, True))
        self.log("furniture", "raw", (x - 1.9, y, z + 3.4), (x + 1.9, y, z + 3.4), 0.1, n=6, bow=0)
        self.rod("furniture", "iron", (x, y, z + 3.4), (x, y, z + 2.4), 0.05)
        self.lathe("furniture", "iron", (x, y, z + 1.4), [(0, 0.35), (0.3, 0.62), (0.75, 0.68), (1.0, 0.58), (1.05, 0.64)], n=12)
        self.col("hearth", (x, y, z + 0.45), (2 * r + 0.9, 2 * r + 0.9, 0.9))

    def chimney(self, x, y, z, top, face=-1, hw=2.0):
        """Rubble hearth against the wall on the +x side with a clay hood and a cob-and-stick stack; opening towards -x (face = -1)."""
        with self.at(T(x, y, z, 0 if face < 0 else 180)):
            self.box("hearth", "rock", (0, 0, 0.35), (3.0, 2 * hw, 0.7), jit=0.05, skip="z")
            self.box("hearth", "rock", (1.25, 0, 2.3), (0.7, 2 * hw - 0.1, 3.2), jit=0.04)
            for sy in (-1, 1):
                for k in range(3):
                    self.box("hearth", "rock", (0.1, sy * (hw - 0.45), 1.2 + k * 1.05), (2.6 + self.u(-.12, .12), 0.95 + self.u(-.08, .08), 1.06), jit=0.06)
            self.box("hearth", "oakdark", (-1.0, 0, 4.15), (0.8, 2 * hw + 0.5, 0.6), jit=0.03)
            lo, hi = ((-1.3, 1.6), hw), ((-0.2, 1.6), 1.0)
            for a, b, za, zb in ((lo, hi, 4.3, 8.2),):
                q0 = [V((a[0][0], -a[1], za)), V((a[0][1], -a[1], za)), V((a[0][1], a[1], za)), V((a[0][0], a[1], za))]
                q1 = [V((b[0][0], -b[1], zb)), V((b[0][1], -b[1], zb)), V((b[0][1], b[1], zb)), V((b[0][0], b[1], zb))]
                for i, o in enumerate(((0, -1, 0), (1, 0, 0), (0, 1, 0), (-1, 0, 0))):
                    j = (i + 1) % 4
                    self.poly("hearth", "plaster", [q0[i], q0[j], q1[j], q1[i]], o)
                self.poly("hearth", "plaster", q0, (0, 0, -1))
            n = max(3, round((top - z - 8.2) / 2.2))
            for i in range(n):
                za, zb = 8.1 + (top - z - 8.1) * i / n, 8.1 + (top - z - 8.1) * (i + 1) / n
                k = 1 - 0.12 * i / n
                self.box("hearth", "plaster", (0.7, 0, (za + zb) / 2), (1.85 * k, 2.05 * k, zb - za + 0.1), rot=(0, 0, self.u(-.04, .04)), jit=0.05)
            for i in range(n * 2):                                               # lath ends of the cob stack
                zz = 8.6 + (top - z - 9.2) * i / (n * 2 - 1)
                self.box("hearth", "oakdark", (0.7, 0, zz), (2.4, 0.16, 0.16) if i % 2 else (0.16, 2.6, 0.16), rot=(0, 0, self.u(-.08, .08)))
            self.box("hearth", "rock", (0.7, 0, top - z + 0.1), (2.1, 2.3, 0.3), jit=0.07)
            self.fire(-0.1, 0, 0.7)
            self.col("hearth", (0, 0, 2.2), (3.0, 2 * hw, 4.4))
            self.col("chimney", (0.7, 0, (4.4 + top - z) / 2), (1.9, 2.1, top - z - 4.4))

    def floor_straw(self, spots):
        for x, y, z, rx, ry in spots:
            self.mound("straw", "hay", (x, y, z), rx, ry, 0.14, n=16, edge=0.02, seed=x + y)
            self.straws("strands", "hay", [(x + self.u(-rx, rx) * 0.95, y + self.u(-ry, ry) * 0.95, z + 0.06) for _ in range(int(rx * ry * 3))], (0.6, 1.3), 0.05, flat=True)

    def ground_floor(self, W, D, surf="earth", z=FLOOR):
        if surf == "planks":
            self.planks("floor", -W / 2, W / 2, -D / 2, D / 2, z - 0.28, z, "floor", "weath", 1.5, 0.05, 0.0, alt=("raw",), altp=0.35)
        else:
            self.sheet("floor", surf, (-W / 2, -D / 2, z), (1, 0, 0), (0, 1, 0), W, D, (0, 0, 1))
        self.col("floor", (0, 0, z / 2), (W, D, z))

    # ------------------------------------------------------------ outdoor props that belong to a house
    def barrel(self, x, y, z=0.0, h=3.6, r=1.25, surf="raw"):
        self.lathe("props", surf, (x, y, z), [(0, r * 0.82), (h * 0.25, r * 0.97), (h * 0.5, r), (h * 0.75, r * 0.97), (h, r * 0.84)], n=14, caps=(False, True))
        for t in (0.2, 0.8):
            self.lathe("props", "iron", (x, y, z + h * t), [(-0.12, r * 0.975), (0.12, r * 0.975)], n=14, caps=(False, False))
        self.col("barrel", (x, y, z + h / 2), (r * 1.8, r * 1.8, h))

    def woodpile(self, x, y0, y1, rows, ln, r=0.45):
        """Split logs stacked along y, ends facing +-x; x = middle of the pile."""
        n = int((y1 - y0) / (2 * r))
        for k in range(rows):
            for i in range(n - k % 2):
                y, z = y0 + r + (i + (k % 2) / 2) * 2 * r, r + k * r * 1.74
                self.log("props", "bark" if self.rng.random() < 0.7 else "raw", (x - ln / 2 + self.u(-.15, .15), y, z), (x + ln / 2 + self.u(-.15, .15), y, z), r * self.u(0.9, 1.02), n=8, bow=0, mid=0)
        h = r * 2 + (rows - 1) * r * 1.74
        self.col("woodpile", (x, (y0 + y1) / 2, h / 2), (ln, y1 - y0, h))

    def eave_straw(self, x0, x1, y, n):
        """Fallen straw along the wall foot."""
        self.straws("strands", "hay", [(self.u(x0, x1), y + self.u(-0.7, 0.7), 0.02) for _ in range(n)], (0.6, 1.4), 0.05, flat=True)
        for _ in range(3):
            self.mound("straw", "hay", (self.u(x0, x1), y, 0.0), self.u(0.9, 1.7), 0.7, 0.2, n=10, rings=2, seed=self.u(0, 6))


# ================================================================ the six houses
def house_a():
    """Saddle-notched round-log cabin of raw logs, golden thatch, clay chimney."""
    h = House(11)
    W, D, r, K = 21.0, 16.5, 1.0, 8
    d0, wx = -8.4, 3.6
    front = [(d0, d0 + DOOR_W, 0, DOOR_TOP), (wx, wx + WIN_W, WIN_Z0, WIN_Z1)]
    back = [(-2.0, 2.0, WIN_Z0, WIN_Z1)]
    grow = lambda q: [(a - (0.75), b + 0.75, c - (0.3 if c else 0), d + 0.6) for a, b, c, d in q]  # noqa: E731
    He = h.log_shell(W, D, K, r, "raw", grow(front), grow(back), rise=9.0)
    yf = -D / 2 - 0.05
    h.opening("frames", d0, d0 + DOOR_W, FLOOR, DOOR_TOP, yf, 2.4, "weath", door=True)
    h.opening("frames", wx, wx + WIN_W, WIN_Z0, WIN_Z1, yf, 2.4, "weath")
    h.opening("frames", -2.0, 2.0, WIN_Z0, WIN_Z1, -yf, 2.4, "weath")
    ridge = h.roof(W, D, He + 0.55, 9.0, 1.9, 1.9, "thatch", 6)
    h.door_leaf("door-raw", d0, yf - 0.95, FLOOR + 0.05)
    h.shutters("red", wx, yf - 1.12)
    h.flap("raw", -2.0, -yf + 1.12, back=True)
    h.ground_floor(W - 1.6, D - 1.6, "planks")
    for x in (-3.6, 3.6):
        h.log("rafters", "raw", (x, -D / 2, He - 0.4), (x, D / 2, He - 0.4), 0.42, n=10)
    h.bed(-5.9, 5.2, FLOOR)
    h.table(5.4, -4.7, FLOOR)
    h.stool(5.2, -2.3, FLOOR)
    h.chimney(7.9, 1.2, FLOOR, ridge + 4.2)
    h.floor_straw([(-3.6, -2.6, FLOOR + 0.01, 3.4, 2.4), (2.6, 2.4, FLOOR + 0.01, 2.4, 1.8)])
    h.barrel(W / 2 - 0.4, -D / 2 - 2.3, h=3.4, r=1.15)
    h.eave_straw(1.0, 8.0, -D / 2 - 1.9, 26)
    h.door, h.chest = V((d0 + DOOR_W / 2, -D / 2 - 3.2, 0)), V((3.6, 5.6, FLOOR))
    return h


def house_b():
    """Plank shack: patched upright boards with straw stuffing, dark old thatch, lean-to with fodder and firewood."""
    h = House(22)
    W, D, H = 17.6, 15.0, 13.5
    d0, wx = -8.0, 3.1
    front = [(d0, d0 + DOOR_W, 0, DOOR_TOP), (wx, wx + WIN_W, WIN_Z0, WIN_Z1)]
    back = [(-3.0, 1.0, WIN_Z0, WIN_Z1)]
    alt = ("raw", "raw", "red", "weathdark")
    for wall, y in ((front, -D / 2), (back, D / 2)):
        s = 1 if y > 0 else -1
        h.planks("walls", -W / 2, W / 2, y + s * 0.02, y + s * 0.3, 0.1, H, "x", "weath", 1.35, holes=wall, alt=alt, altp=0.4)
        h.sheet("walls", "weathtile", (-W / 2, y - s * 0.2, 0.1), (1, 0, 0), (0, 0, 1), W, H - 0.1, (0, -s, 0), [(a + W / 2, b + W / 2, c - 0.1, d - 0.1) for a, b, c, d in wall])
        h.sheet("walls", "weathtile", (-W / 2, y - s * 0.16, 0.1), (1, 0, 0), (0, 0, 1), W, H - 0.1, (0, s, 0), [(a + W / 2, b + W / 2, c - 0.1, d - 0.1) for a, b, c, d in wall])
        h.col_wall("wall front" if y < 0 else "wall back", "x", y, -W / 2 - 0.3, W / 2 + 0.3, 0, H, 0.8, wall)
        h.wall_note("x", y, -W / 2, W / 2, 0.1, H, wall, 1.35)
        for z in (3.0, 11.0) if s > 0 else (12.95,):
            h.box("frames", "raw", (0, y - s * 0.4, z), (W - 0.6, 0.35, 0.6), jit=0.02)
    for sx in (-1, 1):
        x = sx * W / 2
        h.planks("walls", x + sx * 0.02, x + sx * 0.3, -D / 2, D / 2, 0.1, H, "y", "weath", 1.35, alt=alt, altp=0.35) if sx > 0 else \
            h.planks("walls", x - 0.3, x - 0.02, -D / 2, D / 2, 0.1, H, "y", "weath", 1.35, alt=alt, altp=0.35)
        h.sheet("walls", "weathtile", (x - sx * 0.2, -D / 2, 0.1), (0, 1, 0), (0, 0, 1), D, H - 0.1, (-sx, 0, 0))
        h.sheet("walls", "weathtile", (x - sx * 0.16, -D / 2, 0.1), (0, 1, 0), (0, 0, 1), D, H - 0.1, (sx, 0, 0))
        h.col_wall("wall left" if sx < 0 else "wall right", "y", x, -D / 2 + 0.4, D / 2 - 0.4, 0, H, 0.8)
        h.wall_note("y", x, -D / 2, D / 2, 0.1, H, (), 1.35)
        for sy in (-1, 1):
            h.box("frames", "raw", (sx * (W / 2 + 0.05), sy * (D / 2 + 0.05), H / 2), (0.9, 0.9, H), jit=0.03)
    h.gable_boards(W, D, H - 0.02, 7.6, "weath", 0.5, alt)
    h.col_gables(W, D, H, 7.6, 0.8)
    yf = -D / 2
    h.opening("frames", d0, d0 + DOOR_W, FLOOR, DOOR_TOP, yf, 1.0, "raw", door=True, post=0.7)
    h.opening("frames", wx, wx + WIN_W, WIN_Z0, WIN_Z1, yf, 1.0, "raw", post=0.6)
    h.opening("frames", -3.0, 1.0, WIN_Z0, WIN_Z1, -yf, 1.0, "raw", post=0.6)
    h.roof(W, D, H + 0.35, 7.6, 1.7, 1.2, "darkthatch", 5)
    h.door_leaf("door-weath", d0, yf - 0.25, FLOOR + 0.05)
    h.flap("weath", wx, yf - 0.55)
    h.flap("raw", -3.0, -yf + 0.55, back=True)
    h.ground_floor(W - 0.4, D - 0.4, "earth")
    for x in (-2.9, 2.9):
        h.box("frames", "raw", (x, 0, H - 0.3), (0.6, D - 0.4, 0.6))
    # lean-to on the +x side
    xa, xb = W / 2 + 0.3, W / 2 + 6.9
    for y in (-6.8, 0.0, 6.8):
        h.log("frames", "raw", (xb - 0.4, y, 0), (xb - 0.35 + h.u(-.15, .15), y, 8.0), 0.42, 0.36, bow=0.15)
        h.col("lean-to post", (xb - 0.4, y, 4), (0.8, 0.8, 8))
    h.log("frames", "raw", (xb - 0.4, -7.4, 8.2), (xb - 0.4, 7.4, 8.2), 0.36)
    a = math.atan2(2.6, xb + 0.4 - xa)
    ln = (xb + 0.4 - xa) / math.cos(a)
    m = Matrix.Translation((xb + 0.4, -7.7, 8.4)) @ Matrix.Rotation(math.radians(90), 4, "Z") @ Matrix.Rotation(a, 4, "X")
    with h.at(m):                                                               # x runs along world +y, y climbs to the wall
        for i in range(6):
            h.box("frames", "raw", (0.4 + i * 2.92, ln / 2, -0.12), (0.32, ln, 0.3))
        h.planks("roof", 0, 15.4, 0, 0, 0, 0, "floor", "weath") if False else None
        n = 11
        for i in range(n):
            s = h.rng.choice(("weath", "weath", "raw", "weathdark"))
            h.box("roof", s, (15.4 * (i + 0.5) / n, ln / 2 - 0.15 + h.u(-.2, .1), 0.15 + 0.05 * (i % 2)), (15.4 / n + 0.1, ln + 0.2, 0.2), rot=(0, 0, h.u(-.012, .012)), jit=0.03, grain=1)
        h.mound("straw", "hay", (9.5, ln * 0.55, 0.3), 3.2, 2.0, 0.55, n=14, seed=2.0)
        h.col("lean-to roof", (7.7, ln / 2, 0.1), (15.4, ln, 0.5))
    h.woodpile(xa + 2.0, -6.4, -1.8, 5, 3.0)
    h.mound("straw", "hay", (xa + 3.2, 3.6, 0), 2.7, 2.9, 2.8, n=16, rings=4, seed=1.0)
    h.straws("strands", "hay", [(xa + 3.2 + h.u(-2.2, 2.2), 3.6 + h.u(-2.4, 2.4), 0.8) for _ in range(40)], (0.8, 1.5), 0.05)
    h.col("fodder heap", (xa + 3.2, 3.6, 1.0), (4.0, 4.2, 2.0))
    h.bed(-5.2, 5.3, FLOOR)
    h.table(5.3, -5.0, FLOOR, w=3.8)
    h.stool(5.4, -2.7, FLOOR)
    h.fire_ring(5.0, 1.8, FLOOR, 1.7)
    h.floor_straw([(-3.4, -2.2, FLOOR + 0.01, 3.4, 2.6), (1.2, 4.0, FLOOR + 0.01, 1.8, 1.8)])
    h.eave_straw(1.4, 8.0, -D / 2 - 1.4, 24)
    h.door, h.chest = V((d0 + DOOR_W / 2, -D / 2 - 2.4, 0)), V((1.0, 5.8, FLOOR))
    return h


def house_c():
    """Tarred log barn-house: double barn doors in the gable, hayloft with hatch, sod roof, hay inside."""
    h = House(33)
    Wd, Ln, r, K = 20.5, 18.5, 1.0, 8                 # gable width (world x), length (world y)
    rise, hz = 10.2, 17.3
    g = [(-BARN_W / 2 - 0.85, BARN_W / 2 + 0.85, 0, BARN_TOP + 0.6), (-WIN_W / 2 - 0.7, WIN_W / 2 + 0.7, hz - 0.3, hz + 3.9 + 0.5)]
    with h.at(T(0, 0, 0, 90)):                        # ridge along world y; local "left" gable = world front, local y = -world x
        side = [(-2.7, 2.7, WIN_Z0 - 0.3, WIN_Z1 + 0.5)]
        He = h.log_shell(Ln, Wd, K, r, "tar", front=side, left=g, rise=rise)
        ridge = h.roof(Ln, Wd, He + 0.55, rise, 1.6, 1.9, "sod")
        h.opening("frames", -2.0, 2.0, WIN_Z0, WIN_Z1, -Wd / 2 - 0.05, 2.4, "weath")
    yf = -Ln / 2 - 0.05
    h.opening("frames", -BARN_W / 2, BARN_W / 2, FLOOR, BARN_TOP, yf, 2.4, "weath", door=True, post=0.9)
    h.opening("frames", -2.0, 2.0, hz, hz + 3.9, yf, 2.4, "weath")
    for s, sg, x in (("l", -1, -BARN_W / 2 + 0.06), ("r", 1, BARN_W / 2 - 0.06)):
        pass
    h._open("door", "Barn doors", [dict(asset="barn-leaf-l", at=V((-BARN_W / 2 + 0.06, yf - 0.95, FLOOR + 0.05)), axis="up", sign=-1),
                                    dict(asset="barn-leaf-r", at=V((BARN_W / 2 - 0.06, yf - 0.95, FLOOR + 0.05)), axis="up", sign=1)],
            (0, yf - 0.95, FLOOR + BARN_LEAF_H / 2), (BARN_W, 0.8, BARN_LEAF_H), 100, 0.7)
    h.flap("weath", -2.0, yf - 1.12, z1=hz + 3.9)
    # side window (world +x) with a flap: leaf turned to face +x
    h._open("flap", "Shutter", [dict(asset="flap-raw", at=V((Wd / 2 + 1.17, 0, WIN_Z1 - 0.05)), axis="top", sign=-1, turn=90.0)],
            (Wd / 2 + 1.17, 0, WIN_Z1 - 0.05 - SHUT_H / 2), (0.6, WIN_W, SHUT_H), 65)
    h.ground_floor(Wd - 1.6, Ln - 1.6, "earth")
    # hayloft over the front half
    zl = 14.6
    for y in (-7.9, -4.0, -0.2):
        h.log("rafters", "raw", (-Wd / 2, y, zl - 0.6), (Wd / 2, y, zl - 0.6), 0.42, n=10)
    h.planks("floor", -8.6, 8.6, -8.2, 0.2, zl - 0.2, zl, "floor", "weath", 1.7, 0.06, 0.0, alt=("raw",), altp=0.4)
    h.col("hayloft floor", (0, -4.0, zl - 0.1), (17.2, 8.4, 0.2))
    h.mound("straw", "hay", (-3.0, -3.4, zl), 5.0, 3.2, 3.0, n=16, rings=4, seed=4.0)
    h.mound("straw", "hay", (4.2, -4.4, zl), 3.4, 2.8, 2.2, n=14, rings=3, seed=1.5)
    h.straws("strands", "hay", [(h.u(-8, 8), 0.2 + h.u(-0.2, 0.1), zl + 0.02) for _ in range(40)], (0.8, 1.5), 0.05, flat=True)
    h.log("rafters", "raw", (0, -Ln / 2 - 3.0 + 1.2, ridge - 2.4), (0, -Ln / 2 + 3.5, ridge - 2.4), 0.4, n=10)     # hoist beam
    h.rod("rafters", "iron", (0, -Ln / 2 - 1.5, ridge - 2.7), (0, -Ln / 2 - 1.5, ridge - 4.0), 0.07)
    # back half: living corner; hay along the left wall
    h.bed(5.4, 6.4, FLOOR, 180)
    h.table(6.9, 1.6, FLOOR, 90, w=3.8)
    h.stool(4.9, 0.0, FLOOR)
    h.fire_ring(2.6, 2.4, FLOOR, 1.5)
    for x, y, z, rz in ((-7.0, 6.4, 0, 2), (-7.0, 3.9, 0, -3), (-7.0, 5.2, 2.0, 4), (-6.9, -1.0, 0, 1)):
        bale(h, x, y, FLOOR + z, rz)
        h.col("hay bale", (x, y, FLOOR + z + 1), (3.8, 2.3, 2.0))
    h.floor_straw([(0.0, -4.6, FLOOR + 0.01, 5.6, 3.2), (-3.4, 3.0, FLOOR + 0.01, 2.0, 3.4), (4.0, -1.2, FLOOR + 0.01, 2.6, 1.6)])
    h.barrel(9.9, -Ln / 2 - 1.95, h=3.5, r=1.05, surf="weath")
    h.eave_straw(-9.0, 9.0, -Ln / 2 - 1.9, 40)
    h.door, h.chest = V((0, -Ln / 2 - 3.0, 0)), V((-2.6, 7.0, FLOOR))
    return h


def house_d():
    """Crooked timber frame with wattle and daub, deep thatch, stable door in two halves, plain board shutters."""
    h = House(44)
    W, D, H = 22.4, 16.0, 14.2
    d0, wx = -8.6, 5.6
    y0, yb = -D / 2, D / 2
    front = [(d0, d0 + DOOR_W, 0, DOOR_TOP), (wx, wx + WIN_W, WIN_Z0, WIN_Z1)]
    back = [(-2.0, 2.0, WIN_Z0, WIN_Z1)]
    for x in (-10.6, 2.2, 4.8, 7.6, 10.4):
        h.box("frames", "rock", (x, y0, 0.3), (h.u(1.8, 2.3), 1.7, 0.6), rot=(0, 0, h.u(-.1, .1)), jit=0.1, skip="z")
    for wall, y in ((front, y0), (back, yb)):
        s = -1 if y < 0 else 1
        loc = [(a + W / 2, b + W / 2, c - 0.6 if c else 0, d - 0.6) for a, b, c, d in wall]
        h.sheet("walls", "plaster", (-W / 2, y + s * 0.18, 0.6), (1, 0, 0), (0, 0, 1), W, H - 0.6, (0, s, 0), loc)
        h.sheet("walls", "plaster", (-W / 2, y - s * 0.22, 0.6), (1, 0, 0), (0, 0, 1), W, H - 0.6, (0, -s, 0), loc)
        h.col_wall("wall front" if y < 0 else "wall back", "x", y, -W / 2 - 0.4, W / 2 + 0.4, 0, H, 0.9, wall)
        cuts = [(-W / 2, d0 - 0.7), (d0 + DOOR_W + 0.7, W / 2)] if y < 0 else [(-W / 2, W / 2)]
        for a, b in cuts:
            h.box("frames", "oakdark", ((a + b) / 2, y, 0.9), (b - a, 1.0, 0.8), jit=0.03)
        for a, b in ((d0 + DOOR_W + 0.7, wx - 0.6), (wx + WIN_W + 0.6, W / 2)) if y < 0 else ((-W / 2, -2.6), (2.6, W / 2)):
            h.box("frames", "oakdark", ((a + b) / 2, y, 6.4), (b - a, 0.92, 0.65), rot=(0, h.u(-.02, .02), 0), jit=0.03)
        h.box("frames", "oakdark", (0, y, H - 0.35), (W + 0.6, 1.04, 0.9), rot=(0, h.u(-.006, .006), 0), jit=0.03)
        posts = (-W / 2, d0 - 0.35 - 0.0, 2.6, W / 2) if y < 0 else (-W / 2, -6.6, 6.6, W / 2)
        for x in posts:
            if x == d0 - 0.35:
                continue
            h.box("frames", "oakdark", (x, y, H / 2 + 0.3), (0.85, 1.0, H - 0.7), rot=(0, h.u(-.01, .01), 0), jit=0.04)
        for a, b, za, zb in (((2.8, wx - 0.5, 1.2, 6.1), (W / 2 - 1.0, W / 2 - 0.2, 6.6, H - 0.8)) if y < 0 else ((-W / 2 + 0.3, -6.8, 6.6, H - 0.8), (6.8, W / 2 - 0.3, H - 0.8, 6.6))):
            h.box("frames", "oakdark", ((a + b) / 2, y + s * 0.12, (za + zb) / 2), (math.hypot(b - a, zb - za), 0.66, 0.6), rot=(0, -math.atan2(zb - za, b - a), 0), jit=0.03)
    for sx in (-1, 1):
        x = sx * W / 2
        h.sheet("walls", "plaster", (x + sx * 0.18, -D / 2, 0.6), (0, 1, 0), (0, 0, 1), D, H - 0.6, (sx, 0, 0))
        h.sheet("walls", "plaster", (x - sx * 0.22, -D / 2, 0.6), (0, 1, 0), (0, 0, 1), D, H - 0.6, (-sx, 0, 0))
        h.col_wall("wall left" if sx < 0 else "wall right", "y", x, -D / 2 + 0.45, D / 2 - 0.45, 0, H, 0.9)
        for z, t in ((0.9, 0.8), (6.4, 0.65), (H - 0.35, 0.9)):
            h.box("frames", "oakdark", (x, 0, z), (0.9, D - 0.6, t), jit=0.03)
        for y in (-2.7, 2.7):
            h.box("frames", "oakdark", (x, y, H / 2 + 0.3), (0.86, 0.8, H - 0.8), rot=(h.u(-.012, .012), 0, 0), jit=0.03)
        for sy in (-1, 1):
            h.box("frames", "oakdark", (x, sy * 5.3, 3.6), (0.6, 0.6, 6.6), rot=(sy * 0.72, 0, 0))
    # gables: daub with exposed studs, inside and outside
    for sx in (-1, 1):
        for s in (-1, 1):
            h.poly("walls", "plaster", [(sx * W / 2 + s * 0.2, -D / 2, H - 0.05), (sx * W / 2 + s * 0.2, D / 2, H - 0.05), (sx * W / 2 + s * 0.2, 0, H + 9.55)], (s, 0, 0))
        for y in (-5.2, -2.6, 0, 2.6, 5.2):
            ht = 9.6 * (1 - abs(y) / (D / 2)) - 0.3
            h.box("frames", "oakdark", (sx * W / 2, y, H + ht / 2), (0.8, 0.55, ht), jit=0.02)
        h.box("frames", "oakdark", (sx * W / 2, 0, H + 4.4), (0.84, D * 0.5, 0.55), jit=0.02)
    h.col_gables(W, D, H, 9.6, 0.9)
    # a daub patch has fallen off: bare wattle
    for i in range(6):
        h.box("frames", "oak", (-9.9, y0 - 0.24, 2.0 + i * 0.6), (1.5, 0.14, 0.2), rot=(0, h.u(-.05, .05), 0))
    for i in range(3):
        h.box("frames", "oak", (-10.4 + i * 0.5, y0 - 0.3, 3.5), (0.17, 0.14, 3.7))
    h.opening("frames", d0, d0 + DOOR_W, FLOOR, DOOR_TOP, y0 - 0.05, 1.1, "oak", door=True, post=0.7)
    h.opening("frames", wx, wx + WIN_W, WIN_Z0, WIN_Z1, y0 - 0.05, 1.1, "oak", post=0.6)
    h.opening("frames", -2.0, 2.0, WIN_Z0, WIN_Z1, yb + 0.05, 1.1, "oak", post=0.6)
    ridge = h.roof(W, D, H + 0.45, 9.6, 1.75, 1.7, "thatch", 6)
    h.door_leaf("stable-lower", d0, y0 - 0.35, FLOOR + 0.05, h=5.0, kind="door-lower", label="Lower door")
    h.door_leaf("stable-upper", d0, y0 - 0.35, FLOOR + 5.15, h=6.15, kind="door-upper", label="Upper door")
    h.shutters("raw", wx, y0 - 0.62)
    h.flap("weath", -2.0, yb + 0.62, back=True)
    h.ground_floor(W - 0.4, D - 0.4, "earth")
    for x in (-3.4, 3.4):
        h.box("rafters", "raw", (x, 0, H - 0.4), (0.65, D - 0.5, 0.7), jit=0.03)
    h.bed(-7.4, 5.7, FLOOR)
    h.table(7.2, -5.2, FLOOR)
    h.stool(6.4, -2.9, FLOOR)
    h.chimney(9.3, 1.3, FLOOR, ridge + 4.2)
    h.floor_straw([(-3.6, -2.4, FLOOR + 0.01, 4.0, 2.8), (3.4, 2.4, FLOOR + 0.01, 2.8, 2.0)])
    h.barrel(-10.2, y0 - 1.75, h=3.5, r=1.1, surf="weath")
    h.eave_straw(1.6, 9.0, y0 - 1.4, 30)
    h.door, h.chest = V((d0 + DOOR_W / 2, y0 - 2.6, 0)), V((3.4, 5.9, FLOOR))
    return h


def house_e():
    """Woodcutter hut of dark bark logs with fresh shingles, big woodpile, chopping block."""
    h = House(55)
    W, D, r, K = 18.4, 14.4, 0.82, 10
    d0, wx = -7.4, 4.0
    front = [(d0, d0 + DOOR_W, 0, DOOR_TOP), (wx, wx + WIN_W, WIN_Z0, WIN_Z1)]
    back = [(-2.0, 2.0, WIN_Z0, WIN_Z1)]
    grow = lambda q: [(a - 0.7, b + 0.7, c - (0.3 if c else 0), d + 0.6) for a, b, c, d in q]  # noqa: E731
    He = h.log_shell(W, D, K, r, "bark", grow(front), grow(back), rise=7.6)
    yf = -D / 2 - 0.05
    h.opening("frames", d0, d0 + DOOR_W, FLOOR, DOOR_TOP, yf, 2.0, "raw", door=True)
    h.opening("frames", wx, wx + WIN_W, WIN_Z0, WIN_Z1, yf, 2.0, "raw", post=0.6)
    h.opening("frames", -2.0, 2.0, WIN_Z0, WIN_Z1, -yf, 2.0, "raw")
    ridge = h.roof(W, D, He + 0.45, 7.6, 1.8, 1.7, "shingle", shingle=("raw", "raw", "raw", "weath"))
    h.door_leaf("door-raw", d0, yf - 0.75, FLOOR + 0.05)
    h.flap("raw", wx, yf - 0.98)
    h.flap("raw", -2.0, -yf + 0.98, back=True)
    h.ground_floor(W - 1.2, D - 1.2, "earth")
    for x in (-3.2, 3.2):
        h.log("rafters", "raw", (x, -D / 2, He - 0.3), (x, D / 2, He - 0.3), 0.38, n=10)
    h.bed(-5.0, 4.6, FLOOR)
    h.table(5.6, -4.4, FLOOR, w=3.8)
    h.stool(5.4, -2.3, FLOOR)
    h.chimney(6.8, 1.0, FLOOR, ridge + 2.0, hw=1.8)
    h.floor_straw([(-3.0, -2.2, FLOOR + 0.01, 3.4, 2.2), (2.4, 2.2, FLOOR + 0.01, 2.2, 1.8)])
    h.woodpile(W / 2 + 3.1, -6.2, 5.4, 6, 3.0, 0.5)
    h.lathe("props", "bark", (6.4, -D / 2 - 3.6, 0), [(0, 1.6), (0.4, 1.35), (2.2, 1.3)], n=14, jit=0.07, caps=(False, True), capsurf="raw")
    h.box("props", "raw", (6.6, -D / 2 - 3.5, 3.55), (0.22, 0.22, 2.9), rot=(0.4, 0.1, 0.2))
    h.box("props", "iron", (6.55, -D / 2 - 4.05, 2.35), (0.25, 1.1, 0.7), rot=(0.4, 0.1, 0.2))
    h.col("chopping block", (6.4, -D / 2 - 3.6, 1.1), (2.6, 2.6, 2.2))
    for _ in range(7):
        h.log("props", "raw", (q := V((h.u(2.8, 9.4), -D / 2 - h.u(2.0, 4.4), 0.25))), q + V((h.u(-1, 1), h.u(-.8, .8), 0)), 0.24, n=7, bow=0)
    h.eave_straw(2.0, 8.0, -D / 2 - 1.7, 18)
    h.door, h.chest = V((d0 + DOOR_W / 2, -D / 2 - 3.0, 0)), V((2.9, 4.9, FLOOR))
    return h


def house_f():
    """Fisher hut on stilts: porch and steps, patched boards, dark reed thatch, net, drying rack. The door opens inwards (short porch)."""
    h = House(66)
    W, D, H, ZD = 17.4, 12.6, 13.4, 4.5
    d0, wx = -7.5, 3.4
    y0, yb, yp = -D / 2, D / 2, -D / 2 - 4.4
    for x in (-W / 2, 0, W / 2):
        for y in (yp + 0.5, y0 + 0.3, yb - 0.2):
            h.log("frames", "bark", (x + h.u(-.2, .2), y + h.u(-.15, .15), 0), (x, y, ZD + 0.1), 0.62, 0.52, bow=0.15, end="raw")
            h.col("stilt", (x, y, ZD / 2), (1.1, 1.1, ZD))
    for x in (-W / 2, W / 2):
        for a, b in ((yp + 0.5, y0 + 0.3), (y0 + 0.3, yb - 0.2)):
            h.log("frames", "raw", (x + math.copysign(0.6, x), a, 0.5), (x + math.copysign(0.6, x), b, ZD - 0.2), 0.2, n=8, bow=0)
    for y in (yp + 0.5, y0 + 0.3, yb - 0.2):
        h.log("frames", "raw", (-W / 2 - 0.8, y, ZD - 0.05), (W / 2 + 0.8, y, ZD - 0.05), 0.4)
    h.planks("floor", -W / 2 - 0.6, W / 2 + 0.6, yp, yb + 0.5, ZD + 0.22, ZD + FLOOR, "floor", "weath", 1.45, 0.07, 0.0, alt=("raw",), altp=0.25)
    h.col("floor", (0, (yp + yb + 0.5) / 2, ZD + FLOOR / 2), (W + 1.2, yb + 0.5 - yp, FLOOR))
    front = [(d0, d0 + DOOR_W, 0, DOOR_TOP), (wx, wx + WIN_W, WIN_Z0, WIN_Z1)]
    back = [(-2.0, 2.0, WIN_Z0, WIN_Z1)]
    alt = ("raw", "raw", "weathdark")
    with h.at(Matrix.Translation((0, 0, ZD))):
        for wall, y in ((front, y0), (back, yb)):
            s = 1 if y > 0 else -1
            h.planks("walls", -W / 2, W / 2, y + s * 0.02, y + s * 0.3, 0.45, H, "x", "weath", 1.4, holes=wall, alt=alt, altp=0.35)
            h.sheet("walls", "weathtile", (-W / 2, y - s * 0.2, 0.45), (1, 0, 0), (0, 0, 1), W, H - 0.45, (0, -s, 0), [(a + W / 2, b + W / 2, c - 0.45, d - 0.45) for a, b, c, d in wall])
            h.sheet("walls", "weathtile", (-W / 2, y - s * 0.16, 0.45), (1, 0, 0), (0, 0, 1), W, H - 0.45, (0, s, 0), [(a + W / 2, b + W / 2, c - 0.45, d - 0.45) for a, b, c, d in wall])
            h.col_wall("wall front" if y < 0 else "wall back", "x", y, -W / 2 - 0.3, W / 2 + 0.3, FLOOR, H, 0.8, wall)
            h.wall_note("x", y, -W / 2, W / 2, 0.45, H, wall, 1.4)
        for sx in (-1, 1):
            x = sx * W / 2
            a, b = sorted((x + sx * 0.02, x + sx * 0.3))
            h.planks("walls", a, b, -D / 2, D / 2, 0.45, H, "y", "weath", 1.4, alt=alt, altp=0.35)
            h.sheet("walls", "weathtile", (x - sx * 0.2, -D / 2, 0.45), (0, 1, 0), (0, 0, 1), D, H - 0.45, (-sx, 0, 0))
            h.sheet("walls", "weathtile", (x - sx * 0.16, -D / 2, 0.45), (0, 1, 0), (0, 0, 1), D, H - 0.45, (sx, 0, 0))
            h.col_wall("wall left" if sx < 0 else "wall right", "y", x, -D / 2 + 0.4, D / 2 - 0.4, FLOOR, H, 0.8)
            h.wall_note("y", x, -D / 2, D / 2, 0.45, H, (), 1.4)
            for sy in (-1, 1):
                h.box("frames", "raw", (sx * (W / 2 + 0.05), sy * (D / 2 + 0.05), H / 2 + 0.25), (0.8, 0.8, H - 0.5), jit=0.03)
        h.gable_boards(W, D, H - 0.02, 7.6, "weath", 0.5, alt)
        h.col_gables(W, D, H, 7.6, 0.8)
        h.opening("frames", d0, d0 + DOOR_W, FLOOR + 0.02, DOOR_TOP, y0, 1.0, "raw", door=True, post=0.7)
        h.opening("frames", wx, wx + WIN_W, WIN_Z0, WIN_Z1, y0, 1.0, "raw", post=0.6)
        h.opening("frames", -2.0, 2.0, WIN_Z0, WIN_Z1, yb, 1.0, "raw", post=0.6)
        h.roof(W, D, H + 0.35, 7.6, 1.6, 1.3, "darkthatch", 5)
        h.bed(4.9, 4.2, FLOOR, 180)
        h.table(6.4, -3.6, FLOOR, 90, w=3.6)
        h.stool(4.2, -4.0, FLOOR)
        h.fire_ring(4.4, 0.4, FLOOR, 1.2)
        h.floor_straw([(-1.6, 2.6, FLOOR + 0.01, 3.0, 2.0), (-4.2, -2.6, FLOOR + 0.01, 2.6, 2.2)])
        # net on the wall, porch rail, drying rack with fish
        for i in range(9):
            h.box("props", "rope", (2.2 + i * 0.75, y0 - 0.55, 3.2), (0.07, 0.07, 3.6))
        for i in range(6):
            h.box("props", "rope", (5.2, y0 - 0.56, 1.6 + i * 0.65), (6.1, 0.07, 0.07))
        h.box("props", "raw", (5.2, y0 - 0.55, 5.15), (6.6, 0.25, 0.25))
        for a, b in ((-W / 2 - 0.3, -2.8), (3.4, W / 2 + 0.3)):
            for x in (a, b):
                h.log("frames", "raw", (x, yp + 0.4, FLOOR), (x, yp + 0.4, 3.6), 0.2, n=8, bow=0)
            for z in (2.1, 3.4):
                h.log("frames", "raw", (a - 0.2, yp + 0.4, z), (b + 0.2, yp + 0.4, z), 0.15, n=8, bow=0.05)
            h.col("porch rail", ((a + b) / 2, yp + 0.4, FLOOR + 1.6), (b - a + 0.4, 0.4, 3.2))
        h.barrel(7.4, yp + 2.0, FLOOR, 3.3, 1.05, "weath")
        h.door_leaf("door-weath", d0, y0 + 0.2, FLOOR + 0.05, inward=True)
        h.flap("weath", wx, y0 - 0.55)
        h.flap("raw", -2.0, yb + 0.55, back=True)
    for o in h.openables:                                                       # openables are recorded without the frame
        o["collider"]["m"] = Matrix.Translation((0, 0, ZD)) @ o["collider"]["m"]
        for f in o["leaves"]:
            f["at"] = f["at"] + V((0, 0, ZD))
    n, x0, x1 = 5, -2.6, 3.2                                                     # steps down to the bank
    for i in range(n):
        z = (ZD + FLOOR) * (n - i) / (n + 1)
        y = yp - 0.5 - i * 0.88
        h.box("floor", "weath", ((x0 + x1) / 2, y, z - 0.14), (x1 - x0, 1.05, 0.28), jit=0.03)
        h.col(f"step {i + 1}", ((x0 + x1) / 2, y, z / 2), (x1 - x0, 0.92, z))
    for x in (x0 + 0.2, x1 - 0.2):
        h.log("frames", "raw", (x, yp - 0.5 - n * 0.88, 0.12), (x, yp + 0.1, ZD - 0.05), 0.24, n=8, bow=0)
    h.door, h.chest = V((d0 + DOOR_W / 2, yp - 0.5 - n * 0.88 - 0.4, 0)), V((-2.4, 4.6, ZD + FLOOR))
    h.door.x = (x0 + x1) / 2
    return h


# ================================================================ leaves (one mesh, one sheet, pivot = hinge)
def leaf_boards(h, surf, w, ht, side, t=0.5, n=None, x0=0.0, z0=0.0, batten="weath", iron="iron", braces=(True, False), zs=None, hinges=True):
    """Plank leaf from the hinge to side * w; outside = -y (iron straps), inside = +y (ledges and brace)."""
    n = n or max(2, round(w / 1.3))
    b = w / n
    for i in range(n):
        lo = h.u(0.0, 0.12)
        h.box("leaf", surf, (x0 + side * b * (i + 0.5), h.u(-.02, .02), z0 + (lo + ht) / 2), (b - 0.05, t, ht - lo), jit=0.02, grain=2)
    zs = zs or (ht * 0.15, ht * 0.85)
    y = t / 2 + 0.1
    for z in zs:
        h.box("leaf", batten, (x0 + side * w / 2, y, z0 + z), (w - 0.4, 0.22, min(0.8, ht * 0.16)), jit=0.02)
    for a, b_ in zip(zs, zs[1:]):
        dx, dz = w - 1.1, b_ - a - 0.7
        th = math.atan2(dz, dx) * -side
        if braces[0]:
            h.box("leaf", batten, (x0 + side * w / 2, y + 0.02, z0 + (a + b_) / 2), (math.hypot(dx, dz), 0.2, 0.62), rot=(0, th, 0))
        if braces[1]:
            for s in (-1, 1):
                h.box("leaf", batten, (x0 + side * w / 2, -y - 0.02 * s, z0 + (a + b_) / 2), (math.hypot(dx, dz), 0.2, 0.6), rot=(0, s * th, 0))
    if hinges:
        for z in zs:
            sl = min(3.0, w * 0.6)
            h.box("leaf", iron, (x0 + side * (sl / 2 + 0.05), -t / 2 - 0.06, z0 + z), (sl, 0.12, 0.42 if ht > 4.5 else 0.28))
            h.log("leaf", iron, (x0 + side * 0.06, -t / 2 - 0.08, z0 + z - 0.35), (x0 + side * 0.06, -t / 2 - 0.08, z0 + z + 0.35), 0.13, n=8, bow=0, end=iron)


def handle(h, x, z, t=0.5, iron="iron"):
    for sy in (-1, 1):
        y = sy * (t / 2 + 0.06)
        h.box("leaf", iron, (x, y, z), (0.5, 0.12, 1.0))
        h.box("leaf", iron, (x, y + sy * 0.32, z), (0.16, 0.14, 0.95))
        for dz in (-0.4, 0.4):
            h.box("leaf", iron, (x, y + sy * 0.18, z + dz), (0.16, 0.26, 0.14))


def door_leaf(surf, batten):
    def fn():
        h = House(7)
        leaf_boards(h, surf, LEAF_W, LEAF_H, 1, batten=batten, zs=(1.6, 5.6, 9.7))
        handle(h, LEAF_W - 0.8, 4.4)
        h.col("leaf", (LEAF_W / 2, 0, LEAF_H / 2), (LEAF_W, 0.6, LEAF_H))
        return h
    return fn


def stable_leaf(ht):
    def fn():
        h = House(8)
        leaf_boards(h, "red", LEAF_W, ht, 1, batten="weath")
        handle(h, LEAF_W - 0.8, ht * 0.6)
        h.col("leaf", (LEAF_W / 2, 0, ht / 2), (LEAF_W, 0.6, ht))
        return h
    return fn


def barn_leaf(side):
    def fn():
        h = House(9)
        w = BARN_W / 2 - 0.1
        leaf_boards(h, "bark", w, BARN_LEAF_H, side, batten="weathdark", zs=(1.2, BARN_LEAF_H / 2, BARN_LEAF_H - 1.2), braces=(False, True))
        handle(h, side * (w - 0.7), 4.6)
        h.col("leaf", (side * w / 2, 0, BARN_LEAF_H / 2), (w, 0.6, BARN_LEAF_H))
        return h
    return fn


def shutter_leaf(surf, side):
    def fn():
        h = House(10)
        gv = G.SURF[surf][0] == "gv"
        leaf_boards(h, surf, SHUT_W, SHUT_H, side, t=0.3, n=2, batten="oakdark" if gv else "weath", iron="gviron" if gv else "iron")
        h.col("leaf", (side * SHUT_W / 2, 0, SHUT_H / 2), (SHUT_W, 0.4, SHUT_H))
        return h
    return fn


def flap_leaf(surf):
    def fn():
        h = House(12)
        w = 2 * SHUT_W + 0.04
        leaf_boards(h, surf, w, SHUT_H, 1, t=0.3, x0=-w / 2, z0=-SHUT_H, hinges=False)
        for x in (-w * 0.3, w * 0.3):
            h.box("leaf", "iron", (x, -0.21, -0.8), (0.3, 0.12, 1.6))
            h.log("leaf", "iron", (x - 0.3, -0.2, -0.06), (x + 0.3, -0.2, -0.06), 0.12, n=8, bow=0, end="iron")
        h.col("leaf", (0, 0, -SHUT_H / 2), (w, 0.4, SHUT_H))
        return h
    return fn


# ================================================================ hay props
def bale(h, x, y, z, rz=0.0, ln=3.7, w=2.2, ht=2.0):
    """Hand-tied straw bundle: soft rounded block with two bands."""
    with h.at(T(x, y, z, rz)):
        n = 14

        def ring(px, k):
            out = []
            for j in range(n):
                a = math.tau * j / n
                c, s = math.cos(a), math.sin(a)
                q = (abs(c) ** 4 + abs(s) ** 4) ** -0.25
                b = 1 + h.u(-.03, .03)
                out.append(V((px, c * q * w / 2 * k * b, ht / 2 + s * q * ht / 2 * (k if s > 0 else 1.0) * (b if s > 0 else 1.0))))
            return out
        xs = ((-0.5, 0.86), (-0.44, 0.98), (-0.27, 0.93), (0.0, 1.0), (0.27, 0.93), (0.44, 0.98), (0.5, 0.86))
        h.tube("straw", "hay", [ring(ln * a, k) for a, k in xs], capsurf="hay")
        for a in (-0.27, 0.27):
            h.tube("straw", "oakdark", [ring(ln * a + d, 0.965) for d in (-0.06, 0.06)], (False, False))
        h.straws("strands", "hay", [(h.u(-ln / 2, ln / 2), h.u(-w / 2, w / 2) * 0.8, ht - 0.15) for _ in range(9)], (0.4, 0.8), 0.04)


def hay_bale():
    h = House(71)
    bale(h, 0, 0, 0)
    h.col("bale", (0, 0, 1), (3.7, 2.2, 2))
    return h


def hay_bales():
    h = House(72)
    for x, y, z, r in ((-1.95, -0.2, 0, 3), (1.95, 0.1, 0, -4), (-1.8, 2.2, 0, -2), (0.1, 0.5, 1.95, 8), (3.4, -2.6, 0, 62)):
        bale(h, x, y, z, r)
    h.mound("straw", "hay", (0.6, 0, 0), 5.0, 3.6, 0.2, n=18, seed=1.0)
    h.straws("strands", "hay", [(h.u(-4, 5), h.u(-3.4, 3), 0.05) for _ in range(40)], (0.6, 1.3), 0.05, flat=True)
    h.col("bales", (0, 0.8, 1), (7.8, 4.4, 2))
    h.col("top bale", (0.1, 0.5, 2.95), (3.7, 2.4, 2))
    h.col("loose bale", (3.4, -2.6, 1), (2.8, 3.6, 2))
    return h


def haystack():
    """Medieval rick: layered shaggy dome around a pole."""
    h = House(73)
    p = h.part("straw", "hay")
    n, rows = 26, [(0.0, 4.6), (1.5, 5.1), (3.0, 5.0), (4.5, 4.5), (6.0, 3.6), (7.4, 2.4), (8.6, 1.1), (9.4, 0.3)]
    x0, y0, _a, _b = G.SURF["hay"][1][0]
    for k in range(len(rows) - 1):
        (za, ra), (zb, rb) = rows[k], rows[k + 1]
        ph = h.u(0, 6)
        ids, prof = [], []
        for j in range(n):
            a = math.tau * j / n
            wob = 0.16 * math.sin(3 * a + ph) + 0.1 * math.sin(7 * a + 2 * ph)
            jag = (0.16 if j % 2 else -0.16) + h.u(-.08, .08)
            q = [(ra - 0.25 + wob * 0.5, za + (0.0 if k == 0 else 0.12)), (ra + 0.22 + wob, za + (0.05 if k == 0 else jag)),
                 (ra * 0.6 + rb * 0.4 + 0.24 + wob, za + 0.45 * (zb - za)), (rb - 0.18 + wob * 0.5, zb + 0.3)]
            ids.append([h.vert(p, (math.cos(a) * r, math.sin(a) * r, max(0.0, z))) for r, z in q])
            prof.append(q)
        for j in range(n):
            m = (j + 1) % n
            for i in range(3):
                ua, ub = (j % 5) * 48, (j % 5) * 48 + 48
                va, vb = 10 + i * 9, 19 + i * 9
                sh = (k * 47) % 180
                h.face(p, (ids[j][i], ids[m][i], ids[m][i + 1], ids[j][i + 1]),
                       ((x0 + ua, y0 + 235 - va - sh), (x0 + ub, y0 + 235 - va - sh), (x0 + ub, y0 + 235 - vb - sh), (x0 + ua, y0 + 235 - vb - sh)))
    h.lathe("straw", "hay", (0, 0, 9.3), [(0, 0.62), (0.5, 0.42), (0.9, 0.2)], n=12, caps=(False, True))
    h.log("pole", "raw", (0, 0, 8.5), (0.15, 0, 11.4), 0.17, 0.12, n=8, bow=0.05)
    spots = []
    for _ in range(90):
        a, z = h.u(0, math.tau), h.u(0.3, 7.2)
        r = next(ra + (rb - ra) * (z - za) / (zb - za) for (za, ra), (zb, rb) in zip(rows, rows[1:]) if za <= z <= zb)
        spots.append((math.cos(a) * r, math.sin(a) * r, z))
    h.straws("strands", "hay", spots, (0.7, 1.2), 0.05)
    h.mound("straw", "hay", (0, 0, 0), 6.4, 6.2, 0.35, n=20, seed=2.0)
    h.straws("strands", "hay", [(math.cos(a := h.u(0, 6.28)) * (r := h.u(4.8, 6.6)), math.sin(a) * r, 0.05) for _ in range(60)], (0.7, 1.4), 0.05, flat=True)
    h.col("stack foot", (0, 0, 2.5), (8.2, 8.2, 5.0))
    h.col("stack top", (0, 0, 6.6), (5.0, 5.0, 3.2))
    return h


def hay_cart():
    """Two-wheeled farm cart with a load of hay, shafts towards -y."""
    h = House(74)
    zc, R = 2.3, 2.3
    for sx in (-1, 1):
        x, n = sx * 2.75, 16
        p = h.part("cart", "raw")
        for i in range(n):
            a, b = math.tau * i / n, math.tau * (i + 1) / n

            def q(r, t, dx):
                return V((x + dx, math.cos(t) * r, zc + math.sin(t) * r))
            mid = V((0, math.cos((a + b) / 2), math.sin((a + b) / 2)))
            w, ri = 0.22, R - 0.42
            rect = G.SURF["raw"][1][i % len(G.SURF["raw"][1])]
            tan = q(R, b, 0) - q(R, a, 0)
            h._poly(p, "raw", [q(ri, a, -w), q(ri, b, -w), q(R, b, -w), q(R, a, -w)], V((-1, 0, 0)), tan, rect)
            h._poly(p, "raw", [q(ri, a, w), q(ri, b, w), q(R, b, w), q(R, a, w)], V((1, 0, 0)), tan, rect)
            h._poly(p, "iron", [q(R, a, -w), q(R, b, -w), q(R, b, w), q(R, a, w)], mid, tan)
            h._poly(p, "raw", [q(ri, a, -w), q(ri, b, -w), q(ri, b, w), q(ri, a, w)], -mid, tan, rect)
        for i in range(8):
            t = math.tau * i / 8 + 0.2
            h.box("cart", "raw", (x, math.cos(t) * 1.05, zc + math.sin(t) * 1.05), (0.2, 0.3, 1.75), rot=(t - math.pi / 2, 0, 0), grain=2)
        h.log("cart", "raw", (x - 0.45, 0, zc), (x + 0.45, 0, zc), 0.42, bow=0, noise=0)
    h.log("cart", "raw", (-2.6, 0, zc), (2.6, 0, zc), 0.2, n=8, bow=0)
    for i in range(5):
        h.box("cart", "weath", (-1.68 + i * 0.84, 0.3, 2.85), (0.8, 7.0, 0.22), jit=0.02, grain=1)
    for sx in (-1, 1):
        h.box("cart", "raw", (sx * 1.75, -1.6, 2.6), (0.32, 11.0, 0.36), jit=0.02, grain=1)
        for i in range(4):
            y = -2.8 + i * 2.05
            h.log("cart", "raw", (sx * 2.0, y, 2.6), (sx * 2.45, y, 5.0), 0.12, n=6, bow=0)
        for z, x in ((3.7, 2.2), (4.7, 2.4)):
            h.box("cart", "weath", (sx * x, 0.3, z), (0.14, 6.9, 0.42), jit=0.02, grain=1)
    for y in (-3.1, 3.7):
        h.box("cart", "weath", (0, y, 3.5), (4.0, 0.16, 1.1), jit=0.02)
    h.log("cart", "raw", (0, -3.0, 0), (0, -3.0, 2.6), 0.16, n=8, bow=0)          # prop stick
    h.mound("straw", "hay", (0, 0.3, 2.98), 2.35, 3.75, 3.6, n=18, rings=5, edge=0.6, seed=3.0)
    h.straws("strands", "hay", [(h.u(-1.7, 1.7), h.u(-2.5, 3.2), 4.6 + h.u(0, 0.9)) for _ in range(50)], (0.8, 1.5), 0.05)
    h.straws("strands", "hay", [(h.u(-3.4, 3.4), h.u(-3.4, 4.6), 0.04) for _ in range(40)], (0.6, 1.3), 0.05, flat=True)
    h.col("cart", (0, 0.3, 3.0), (6.0, 7.2, 4.0))
    h.col("load", (0, 0.3, 5.6), (3.4, 5.4, 1.6))
    return h


def straw_patch():
    h = House(75)
    h.mound("straw", "hay", (0, 0, 0), 4.2, 3.1, 0.16, n=20, edge=0.01, seed=0.7)
    h.straws("strands", "hay", [(math.cos(a := h.u(0, 6.28)) * (r := 5.2 * h.u(0, 1) ** 0.6), math.sin(a) * r * 0.75, 0.08) for _ in range(150)], (0.6, 1.5), 0.05, flat=True)
    h.col("flat, not solid", (0, 0, 0.05), (8, 6, 0.1))
    return h


HOUSES = {"house-a": (house_a, "Log cabin", "log-a"), "house-b": (house_b, "Plank shack", "shack"), "house-c": (house_c, "Barn-house", "barn"),
          "house-d": (house_d, "Timber-frame cottage", "cottage"), "house-e": (house_e, "Woodcutter hut", "hut"), "house-f": (house_f, "Fisher hut on stilts", "stilts")}
HINGE = "hinge line at the bottom of the leaf, centre of the thickness; outside = -Y; turns about the vertical"
HEAD = "hinge line at the head of the leaf, middle of the width, centre of the thickness; outside = -Y; turns about the horizontal X"
PARTS = {
    "door-raw": (door_leaf("raw", "weath"), "Ledged plank door leaf 8.86 x 11.25, raw boards, runs to +x from the hinge", HINGE),
    "door-weath": (door_leaf("weath", "raw"), "Ledged plank door leaf 8.86 x 11.25, weathered boards, runs to +x from the hinge", HINGE),
    "stable-lower": (stable_leaf(5.0), "Lower half of the stable door 8.86 x 5.0, faded red boards, runs to +x from the hinge", HINGE),
    "stable-upper": (stable_leaf(6.15), "Upper half of the stable door 8.86 x 6.15, faded red boards, runs to +x from the hinge", HINGE),
    "barn-leaf-l": (barn_leaf(1), "Left barn door leaf 5.9 x 12.25 with crossed braces, runs to +x from the hinge", HINGE),
    "barn-leaf-r": (barn_leaf(-1), "Right barn door leaf 5.9 x 12.25 with crossed braces, runs to -x from the hinge", HINGE),
    "shutter-red-l": (shutter_leaf("red", 1), "Left window shutter 1.94 x 3.8, faded red, runs to +x from the hinge", HINGE),
    "shutter-red-r": (shutter_leaf("red", -1), "Right window shutter 1.94 x 3.8, faded red, runs to -x from the hinge", HINGE),
    "shutter-raw-l": (shutter_leaf("raw", 1), "Left window shutter 1.94 x 3.8, raw boards, runs to +x from the hinge", HINGE),
    "shutter-raw-r": (shutter_leaf("raw", -1), "Right window shutter 1.94 x 3.8, raw boards, runs to -x from the hinge", HINGE),
    "flap-raw": (flap_leaf("raw"), "Top-hung window flap 3.92 x 3.8, raw boards", HEAD),
    "flap-weath": (flap_leaf("weath"), "Top-hung window flap 3.92 x 3.8, weathered boards", HEAD),
    "haystack": (haystack, "Haystack (rick) around a pole, 10 studs wide, 11 high, layered shaggy straw", "ground, middle"),
    "hay-bale": (hay_bale, "Hand-tied straw bale 3.7 x 2.2 x 2.0", "ground, middle"),
    "hay-bales": (hay_bales, "Group of five straw bales with loose straw", "ground, middle"),
    "hay-cart": (hay_cart, "Two-wheeled farm cart with a load of hay, shafts towards the front", "ground, middle under the axle"),
    "straw-patch": (straw_patch, "Flat scattered straw 10 x 8 for yards, stables and floors", "ground, middle"),
}
CENTRED = "middle of the plot (bounding box with closed leaves), ground z = 0, front (door) = -Y (glTF +Z)"


# ================================================================ checks
def leaf_matrix(o, f, angle):
    """Blender matrix of a leaf at an open angle (degrees), like src/client/EldoriaDoors.client.luau."""
    m = Matrix.Translation(f["at"]) @ Matrix.Rotation(math.radians(f.get("turn", 0.0)), 4, "Z")
    return m @ Matrix.Rotation(math.radians(angle * f["sign"]), 4, "Z" if f["axis"] == "up" else "X")


def tree(points_faces):
    return BVHTree.FromPolygons(points_faces[0], points_faces[1])


def polygons(h, skip=()):
    v, f = [], []
    for (name, _s), p in h.parts.items():
        if name in skip:
            continue
        b = len(v)
        v += p.co
        f += [[i + b for i in q[0]] for q in p.faces]
    return v, f


def check_winding(key, h, skip=("straw", "strands", "foliage")):
    """Every face of every closed box (final, transformed geometry) must point away from the box centre; returns the offending boxes."""
    bad = []
    for p, a, b, name in h.solids:
        if name in skip or b <= a:
            continue
        pts = [p.co[i] for f in p.faces[a:b] for i in f[0]]
        cen = sum(pts, V()) / len(pts)
        for f in p.faces[a:b]:
            q = [p.co[i] for i in f[0]]
            n = (q[2] - q[0]).cross(q[3] - q[1]) if len(q) == 4 else (q[1] - q[0]).cross(q[2] - q[0])
            if n.dot(sum(q, V()) / len(q) - cen) < 0:
                bad.append((key, name, tuple(round(x, 1) for x in cen)))
                break
    return bad


def check_house(key, h, leaves):
    out = []
    lo, hi = h.bounds()
    size = hi - lo
    assert size.x <= SLOT[0] + 1e-3 and size.y <= SLOT[1] + 1e-3, (key, "larger than the slot", tuple(size))
    assert lo.z > -0.25, (key, "below ground", lo.z)
    solid = polygons(h, ("straw", "strands", "foliage"))
    bvh = tree(solid)
    nr, gaps = check_walls(key, h, bvh)
    for g_ in gaps[:12]:
        print("WALL GAP", *g_)
    assert not gaps, (key, f"{len(gaps)} of {nr} rays see through the board walls")
    if nr:
        out.append(f"{key}: {nr} wall rays (joints, opening edges, both sides) all meet a front face")
    for o in h.openables:
        for f in o["leaves"]:
            v, fc = polygons(leaves[f["asset"]])
            for k in range(0, 11):
                m = leaf_matrix(o, f, o["angle"] * k / 10)
                pts = [m @ q for q in v]
                ax = (0, 1) if f["axis"] == "up" else (1, 2)              # skip what is close to the hinge line
                far = [q for q in fc if all(math.hypot(v[i][ax[0]], v[i][ax[1]]) > 1.0 for i in q)]
                hit = bvh.overlap(BVHTree.FromPolygons(pts, far))
                if hit:
                    i = hit[0][0]
                    c = sum((solid[0][j] for j in solid[1][i]), V()) / len(solid[1][i])
                    raise AssertionError((key, o["id"], f["asset"], f"leaf hits the house at {o['angle'] * k / 10:.0f} deg", len(hit), tuple(round(x, 2) for x in c)))
        if o["kind"].startswith("door"):                     # doorway free of geometry: 8 wide, 11 high above the floor
            c = o["collider"]["m"].translation
    doors = [o for o in h.openables if o["kind"].startswith("door")]
    c = doors[0]["collider"]["m"].translation
    z0 = min(o["collider"]["m"].translation.z - o["collider"]["size"].z / 2 for o in doors)
    for dx in (-3.95, -2, 0, 2, 3.95):
        for dz in (0.1, 3, 6, 9, 11.0):
            q = V((c.x + dx, c.y - 1.8, z0 + dz))
            hit = bvh.ray_cast(q, V((0, 1, 0)), 3.6)
            assert hit[0] is None, (key, "doorway blocked", tuple(hit[0]), dx, dz)
    # walk: 5 high, 2 wide body from the door to the middle of the room and to the chest spot, against the collision boxes
    boxes = [b for b in h.boxes if not b["name"].startswith("floor")]
    steps = [V((c.x, c.y + 0.4 + t, z0)) for t in (0, 1, 2, 3, 4)]
    end = h.chest + V((0, -2.6, 0))
    a = steps[-1]
    steps += [a.lerp(V((end.x, end.y, z0)), t / 12) for t in range(1, 13)]
    for s in steps:
        for b in boxes:
            q = b["m"].inverted() @ (s + V((0, 0, 2.6)))
            near = V([max(-b["size"][i] / 2, min(b["size"][i] / 2, q[i])) for i in range(3)])
            d = b["m"].to_3x3() @ (q - near)
            assert not (math.hypot(d.x, d.y) < 1.0 and abs(d.z) < 2.3), (key, "way to the chest blocked by", b["name"], tuple(round(x, 1) for x in s))
    for b in boxes:                                              # chest spot 3 x 2 x 2.4 is free
        q = b["m"].inverted() @ (h.chest + V((0, 0, 1.2)))
        assert any(abs(q[i]) > b["size"][i] / 2 + (1.0 if i < 2 else 1.1) for i in range(3)), (key, "chest spot blocked by", b["name"])
    out.append(f"{key}: bounds {size.x:.1f} x {size.y:.1f} x {size.z:.1f}, {len(h.boxes)} boxes, {len(h.openables)} openables free to swing, doorway and way to the chest clear")
    return out


def check_walls(key, h, bvh):
    """See-through check of the board walls: rays across the wall from outside and from inside at every board joint and at both edges of every
    opening; each ray must meet a front face (normal against the ray) inside the wall thickness. Returns the gaps."""
    bad, n = [], 0
    for wl in h.walls:
        ix, iy = (0, 1) if wl["along"] == "x" else (1, 0)            # index along the wall / across it
        off = wl["off"]
        line = wl["fixed"] + off[iy]
        holes = [(q[0] + off[ix], q[1] + off[ix], q[2] + off.z, q[3] + off.z) for q in wl["holes"]]
        a0, a1, z0, z1 = wl["a0"] + off[ix], wl["a1"] + off[ix], wl["z0"] + off.z, wl["z1"] + off.z
        js = [j + off[ix] for j in wl["joints"]]
        xs = {x for j in js for x in (j - 0.02, j, j + 0.02)} | {x for q in holes for e in (q[0], q[1]) for x in (e - 0.02, e - 0.1, e - 0.3, e + 0.02, e + 0.1, e + 0.3)}
        xs |= {a0 + (a1 - a0) * (i + 0.5) / len(js) for i in range(len(js))} if js else set()
        zs = {z0 + 0.3, z1 - 0.3, (z0 + z1) / 2} | {z0 + (z1 - z0) * k / 9 for k in range(1, 9)} | {q[2] + e for q in holes for e in (0.02, 0.3, 1.0, 1.9, 2.8, 3.7) if q[2] + e < q[3]} | {q[3] - 0.02 for q in holes}
        for x in sorted(x for x in xs if a0 + 0.05 < x < a1 - 0.05):
            for z in sorted(zs):
                if z <= z0 + 0.05 or z >= z1 - 0.05 or any(q[0] + 0.001 < x < q[1] - 0.001 and q[2] + 0.001 < z < q[3] - 0.001 for q in holes):
                    continue
                for side in (1, -1):
                    o, d = V((0, 0, z)), V((0, 0, 0))
                    o[ix], o[iy], d[iy] = x, line + side * 3.0, -side
                    found, q = False, o
                    for _ in range(12):
                        hit = bvh.ray_cast(q, d, 6.5)
                        if hit[0] is None:
                            break
                        if hit[1].dot(d) < 0 and abs(hit[0][iy] - line) <= 0.6:
                            found = True
                            break
                        q = hit[0] + d * 1e-3
                    n += 1
                    if not found:
                        bad.append((key, wl["along"], round(line, 2), round(x, 2), round(z, 2), "ray from +" if side > 0 else "ray from -"))
    return n, bad


def make(key):
    if key in HOUSES:
        h = HOUSES[key][0]()
        lo, hi = h.bounds()
        h.shift((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, 0))
        return h
    return PARTS[key][0]()


# ================================================================ output
def build(key, h):
    house = key in HOUSES
    desc, pivot = (HOUSES[key][0].__doc__.strip(), CENTRED) if house else PARTS[key][1:]
    asset = PREFIX + key
    chunks = h.chunks()
    title = "Woodhouse " + key.replace("-", " ").title()
    b = L.Build(asset, title, 3000 * len(chunks), xy_tol=200.0, props={"eldoria_world": "greenvale", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "wood house kit",
                "eldoria_waive": "" if house else "min Z"})
    h.emit(b)
    k = IM.STUD
    prox = []
    for i, x in enumerate(h.boxes):
        name = f"{i + 1:02d} {x['name']}"
        s = x["size"] / 2
        b.col_hull(name, [(x["m"] @ V((sx * s.x, sy * s.y, sz * s.z))) * k for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], "whole model")
        prox.append({"name": f"COL {name}", "fidelity": "Box"})
    for m in b.modules:
        if house and m["name"].split()[0] in ("furniture", "hearth", "straw", "strands", "props", "foliage"):
            m["role"] = "detail"
    L.finalize(b, dict(description=desc if desc.endswith(".") else desc + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                       notes="Studs. Placement, hinges, colliders and collision boxes: tools/studio/vr_woodhouse_data.luau (generated). Visual meshes CanCollide = false."),
               previews=False, replace=True, trim=False)
    sp = IM.REPO / "assets/specs" / f"{asset}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    used = sorted({p.sheet for p in h.parts.values()})
    for m in spec["modules"]:
        m.pop("cell_origin_m"), m.pop("cell_modules")
    spec["maxTriangles"], spec["maxTrianglesPerMesh"] = 3000 * len(chunks), 3000
    spec["budgetBasis"] = f"3000 per mesh x {len(chunks)} meshes (Model kit brief; one material per mesh)"
    spec["textures"] = {
        "convention": "docs/TRIM-SHEET-CONVENTION.md", "sheets": [G.ST.Sheet(G.SHEET_KEY[s], False).mat_name for s in used],
        "files": [f"assets/textures/{G.SHEET_NAME[s].split('-')[0]}/{G.SHEET_NAME[s]}-{c}.png" for s in used for c in ("albedo", "normal", "roughness")],
        "note": "both sheets already uploaded (assets/studio/trim-sheet-ids.json); nothing new generated; one sheet per mesh; colour variation by choosing different boards of a cell",
        "vertexColour": "Col: grey ambient occlusion only; not verified in Studio together with a SurfaceAppearance", "studioStatus": "GLB not imported or uploaded"}
    spec["collision"]["note"] = "boxes (tilted ones for the roofs); visual meshes CanCollide = false; the leaves have an own Collider part, see docs/OPENABLES.md"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tags = {"woodhouse", "kit", "wood", "medieval", "poor"} | ({"house", "enterable", "thatch"} if house else {"hay", "straw"} if "hay" in key or "straw" in key else {"door", "openable"})
    (IM.REPO / "assets/catalog/models" / f"{asset}.json").write_text(json.dumps({
        "id": asset, "summary": spec["description"], "category": "structure" if house else "prop", "realms": ["human"], "tags": sorted(tags), "ids": [],
        "notes": f"Pivot: {pivot}. Placement data: tools/studio/vr_woodhouse_data.luau. Built only: not imported, uploaded or placed."}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("BUILT", asset, spec["dimensions"], ", ".join(f"{m['name']}={m['triangles']}" for m in spec["modules"]))


def g(v):
    return (v[0], v[2], -v[1])


def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, str):
        return '"' + v + '"'
    if isinstance(v, (int, float)):
        return f"{round(float(v), 3) + 0.0:g}"
    if isinstance(v, dict):
        return "{ " + ", ".join(f"{k} = {lua(x)}" for k, x in v.items() if x is not None) + " }"
    return "{ " + ", ".join(lua(x) for x in v) + " }"


def box_row(b):
    """Box as a part: position, size; a tilted box also carries its x and y axes for CFrame.fromMatrix."""
    r, s = b["m"].to_3x3(), b["size"]
    row = dict(name=b["name"], position=g(b["m"].translation))
    ax = [max(range(3), key=lambda i: abs(r.col[k][i])) for k in range(3)]
    if all(abs(abs(r.col[k][ax[k]]) - 1) < 1e-4 for k in range(3)):
        w = [0.0] * 3
        for k in range(3):
            w[ax[k]] = s[k]
        row["size"] = (w[0], w[2], w[1])
    else:
        row["size"] = (s.x, s.z, s.y)
        row["xAxis"], row["yAxis"] = g(r.col[0]), g(r.col[2])
    return row


def write_data(models):
    o = ["-- Generated by tools/gen/wood_house_kit.py. Do not edit by hand.",
         "-- House frame = module pivot of env-woodhouse-house-*: x right, y up, z towards the street (front = +Z), studs, ground y = 0.",
         "-- bounds: centred on the pivot with closed leaves. doorPoint: on the ground in front of the door. chestSpot: floor point, front = +Z.",
         "-- boxes: collision parts (visual meshes never collide); without xAxis/yAxis axis-aligned, else CFrame.fromMatrix(position, xAxis, yAxis).",
         "-- openables: one Model tagged EldoriaOpenable each (docs/OPENABLES.md): set OpenAngle, OpenSeconds, Label; collider = part `Collider`.",
         "-- leaves: asset pivot goes to `position`, turned by `yaw` degrees about +Y; the hinge is at the asset pivot. Attachment `Hinge` in the",
         "-- house frame: CFrame.fromMatrix(position, hingeX, hingeY); the leaf turns about hingeY by OpenAngle * hingeSign.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tslot = {lua(SLOT)},", f"\tdoorway = {{ width = {lua(DOOR_W)}, height = {lua(DOOR_TOP - FLOOR)} }},", "\thouses = {"]
    for key, (_fn, label, _t) in HOUSES.items():
        h = models[key]
        lo, hi = h.bounds()
        o += [f'\t\t["{key}"] = {{', f"\t\t\tasset = {lua(PREFIX + key)},", f"\t\t\tlabel = {lua(label)},", f"\t\t\tfootprint = {lua((hi.x - lo.x, hi.y - lo.y))},",
              f"\t\t\theight = {lua(hi.z)},", f"\t\t\tdoorPoint = {lua(g(h.door))},", f"\t\t\tchestSpot = {lua(g(h.chest))},", "\t\t\topenables = {"]
        for p in h.openables:
            c = box_row(p["collider"])
            o += ["\t\t\t\t{", f"\t\t\t\t\tid = {lua(p['id'])}, label = {lua(p['label'])}, openAngle = {lua(p['angle'])}, openSeconds = {lua(p['seconds'])},",
                  f"\t\t\t\t\tcollider = {lua(dict(position=c['position'], size=c['size']))},", "\t\t\t\t\tleaves = {"]
            for i, f in enumerate(p["leaves"], 1):
                r = Matrix.Rotation(math.radians(f.get("turn", 0.0)), 3, "Z")
                hx, hy = (r @ V((1, 0, 0)), V((0, 0, 1))) if f["axis"] == "up" else (V((0, 0, -1)), r @ V((1, 0, 0)))
                o.append("\t\t\t\t\t\t" + lua(dict(name=f"Leaf{i}", asset=PREFIX + f["asset"], position=g(f["at"]), yaw=f.get("turn", 0.0), hingeX=g(hx), hingeY=g(hy), hingeSign=f["sign"])) + ",")
            o += ["\t\t\t\t\t},", "\t\t\t\t},"]
        o += ["\t\t\t},", "\t\t\tboxes = {"] + [f"\t\t\t\t{lua(box_row(b))}," for b in h.boxes] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "\tprops = {"]
    for key in ("haystack", "hay-bale", "hay-bales", "hay-cart", "straw-patch"):
        h = models[key]
        lo, hi = h.bounds()
        o += [f'\t\t["{key}"] = {{', f"\t\t\tasset = {lua(PREFIX + key)},", f"\t\t\tfootprint = {lua((hi.x - lo.x, hi.y - lo.y))},", "\t\t\tboxes = {"]
        o += [f"\t\t\t\t{lua(box_row(b))}," for b in h.boxes if "not solid" not in b["name"]] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "}", ""]
    DATA.write_text("\n".join(o), encoding="ascii", newline="\n")
    print("DATA", DATA.name)


# ================================================================ previews (from the saved .blend files)
def place(key, m, scene, exclude=()):
    name = f"src {key}"
    if name not in bpy.data.collections:
        with bpy.data.libraries.load(str(IM.REPO / "assets/source" / f"{PREFIX}{key}.blend"), link=False) as (src, dst):
            dst.collections = [c for c in src.collections if c.startswith("ENV | ")]
        dst.collections[0].name = name
        for im in bpy.data.images:
            f = Path(im.filepath.replace("\\", "/")).name
            if "-trim-" in f and (IM.REPO / "assets/textures" / f.split("-")[0] / f).exists():
                im.filepath = str(IM.REPO / "assets/textures" / f.split("-")[0] / f)
    for o in bpy.data.collections[name].all_objects:
        if o.type == "MESH" and not any(e in o.name for e in exclude):
            d = bpy.data.objects.new(o.name, o.data)
            d.matrix_world = m @ Matrix.Translation(o.location)
            scene.collection.objects.link(d)


def stage(draft):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    s = bpy.context.scene
    IM.cycles(s, 1300, 900, 24 if draft else 72)
    IM.sky(s, sun_dir=(0.45, -0.85, 0.6), sun=3.2, sky_col=(0.5, 0.6, 0.72), strength=0.9, angle=2.0)
    me = bpy.data.meshes.new("ground")
    me.from_pydata([(-400, -400, 0), (400, -400, 0), (400, 400, 0), (-400, 400, 0)], [], [(0, 1, 2, 3)])
    me.materials.append(L.C.material("ground", "#5D6B3A", 0.95))
    s.collection.objects.link(bpy.data.objects.new("ground", me))
    return s


def put_house(s, key, h, at, opened, exclude=()):
    place(key, at, s, exclude)
    for i, o in enumerate(h.openables):
        a = o["angle"] if (opened is True or (opened and i in opened)) else 0.0
        for f in o["leaves"]:
            place(f["asset"], at @ leaf_matrix(o, f, a), s)


def views(keys, models, draft):
    for key in keys:
        h = models[key]
        lo, hi = h.bounds()
        c, r = V((0, 0, hi.z * 0.46)), (hi - lo).length
        for state, op in (("closed", ()), ("open", True)):
            s = stage(draft)
            put_house(s, key, h, Matrix.Identity(4), op)
            IM.figure(s, h.door + V((8.0, -1.0, 0)))
            shots = (("front", (0.0, -1, 0.10)), ("side", (1, 0, 0.12)), ("rear", (0.0, 1, 0.10)), ("three-quarter", (0.75, -1, 0.32))) if not op else (("open", (-0.55, -1, 0.12)),)
            for nm, d in shots:
                for o in s.objects:
                    if o.name.startswith("sun"):
                        o.rotation_euler = (-V((0.45, 0.85 if nm == "rear" else -0.85, 0.6))).to_track_quat("-Z", "Y").to_euler()
                IM.shoot(s, PREVIEWS / f"{key}-{nm}.png", c + V(d).normalized() * r * 1.25, c, 36)
        s = stage(draft)                                                       # interior from above, roof taken off
        put_house(s, key, h, Matrix.Identity(4), True, ("roof", "rafters", "foliage"))
        IM.shoot(s, PREVIEWS / f"{key}-interior.png", V((2, -20, 36)), V((0, 0.5, 4)), 34)
    if not draft or len(keys) == len(HOUSES):
        s = stage(draft)
        s.render.resolution_x, s.render.resolution_y = 2600, 760
        for i, key in enumerate(HOUSES):
            put_house(s, key, models[key], T((i - 2.5) * 36, 0, 0), (0,) if i % 2 else (1,))
        for key, x, y in (("haystack", -90, -20), ("hay-cart", -54, -19), ("hay-bales", 18, -20), ("hay-bale", 54, -17), ("straw-patch", 0, -19), ("haystack", 90, -22)):
            place(key, T(x, y, 0, 20), s)
        IM.shoot(s, PREVIEWS / "lineup.png", V((0, -196, 26)), V((0, 0, 9)), 30)
        s = stage(draft)
        for i, key in enumerate(("haystack", "hay-cart", "hay-bales", "hay-bale", "straw-patch")):
            place(key, T((-19, -4, 9, 17.5, 26)[i], 0, 0, (0, 35, 10, 25, 0)[i]), s)
        IM.figure(s, (-11.5, -3, 0))
        IM.shoot(s, PREVIEWS / "hay-props.png", V((6, -40, 15)), V((3.5, 0, 3.5)), 30)
        s = stage(draft)
        x = -26.0
        for key in ("door-raw", "door-weath", "stable-lower", "barn-leaf-l", "shutter-red-l", "shutter-raw-l", "flap-raw", "flap-weath"):
            place(key, T(x, 0, 4 if key.startswith("flap") else 0.05), s)
            if key == "stable-lower":
                place("stable-upper", T(x, 0, 5.15), s)
            x += {"d": 10, "s": 10 if key.startswith("stable") else 5.0, "b": 8, "f": 5}[key[0]]
        IM.shoot(s, PREVIEWS / "leaves.png", V((-1, -46, 7)), V((-1, 0, 5)), 28)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def names(flag):
        i = argv.index(flag) + 1
        return argv[i].split(",") if i < len(argv) and not argv[i].startswith("--") else None
    only = names("--only") if "--only" in argv else None
    models = {k: make(k) for k in (*HOUSES, *PARTS)}
    for kk, hh in models.items():
        assert all(sum(len(f[0]) - 2 for f in c[2]) <= 3000 for c in hh.chunks()), kk
    wound = [w for kk, hh in models.items() for w in check_winding(kk, hh)]
    for w in wound[:12]:
        print("WINDING BAD", *w)
    print(f"WINDING {'FAIL' if wound else 'OK'}: {len(wound)} inside-out boxes in {len(models)} models")
    assert not wound, f"{len(wound)} inside-out boxes"
    for kk in HOUSES:
        if not only or kk in only or "--views" in argv:
            for line in check_house(kk, models[kk], models):
                print("CHECK OK", line)
    if "--check" in argv:
        for kk, hh in models.items():
            print("SIZE", kk, len(hh.chunks()), "meshes", hh.tris(), "tris")
    elif "--views" in argv:
        views(names("--views") or list(HOUSES), models, "--draft" in argv)
    else:
        for kk in only or list(models):
            build(kk, models[kk])
        if not only:
            write_data(models)
