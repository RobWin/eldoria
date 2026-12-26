"""env-orchouse-*: orc settlement buildings as game modules (long hut, loot hut, chief hall, watchtower, palisade gate, three small huts).

Crude dark timber, stitched hides over crooked poles, tusks and ribs, rusty iron, spikes, skull trophies and red war cloth; nothing is square or
level. Structure, checks and data format come from tools/gen/wood_house_kit.py (same frame: studs, x right, y into the house, front = -y,
ground z = 0, pivot = middle of the plot); tusk curves from tools/gen/ashlands.py. All meshes use one uploaded sheet: "Blacktusk | trim sheet".
Plot limits are per module (PLOT; sizes from tools/design/settlement_plans.py). Data table: tools/studio/vr_orchouse_data.luau.

  blender --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/gen/orc_house_kit.py -- \
      [--only long-hut,door-l] [--check] [--views [long-hut,...]] [--draft]
--check runs the geometry checks and writes nothing; --views only renders preview sheets from the saved .blend files
(assets/previews/orc_houses/). A full build (no --only) also writes the data table.
"""
from __future__ import annotations

import json
import math
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))

import bpy  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402
from mathutils.bvhtree import BVHTree  # noqa: E402

import wood_house_kit as W  # noqa: E402
from ashlands import bez  # noqa: E402

G, IM, L, V, T = W.G, W.IM, W.L, Vector, W.T
FLOOR, DOOR_W, DOOR_TOP, LEAF_H = W.FLOOR, W.DOOR_W, W.DOOR_TOP, W.LEAF_H
PREFIX = "env-orchouse-"
GEN = "tools/gen/orc_house_kit.py"
DATA = IM.REPO / "tools/studio/vr_orchouse_data.luau"
PREVIEWS = IM.REPO / "assets/previews/orc_houses"
PLOT = {"long-hut": (44.0, 22.0), "loot-hut": (22.0, 18.0), "chief-hall": (30.0, 26.0), "watchtower": (19.0, 19.0), "palisade-gate": (34.0, 10.0),
        "hut-ribs": (20.0, 18.0), "hut-steep": (20.0, 18.0), "hut-scrap": (22.0, 18.0)}
GATE_W, GATE_H, GATE_LEAF_H = 13.0, 14.2, 13.4
W.PREFIX = PREFIX                                   # W.place loads the .blend files by this prefix

cell = G.cell
G.SURF.update({                                     # this process only: orc palette, everything on the Blacktusk sheet
    "raw": ("bt", [cell(3, 45, 135, 75, 227), cell(4, 5, 100, 25, 190), cell(4, 35, 20, 55, 85), cell(8, 80, 0, 160, 240)], 40, 8, False),
    "log": ("bt", [cell(8, 64, 0, 170, 240), cell(8, 80, 0, 160, 240), cell(8, 0, 0, 40, 240)], 32, 12, False),
    "end": ("bt", [cell(3, 45, 135, 75, 227)], 40, 15, False),
    "weathdark": ("bt", G.boards(4, 30, (78, 7, 90, 95, 26, 32, 88, 112), only=(0, 1, 2, 4)), 40, 8, False),
    "hay": ("bt", [cell(12)], 50, 7, False),
    "rock": ("bt", [cell(1)], 40, 40, False),
    "oakdark": ("bt", [cell(8, 80, 0, 160, 240)], 40, 4.5, False),
    "tile": ("bt", [cell(6)], 32, 30, False),
    "rope": ("bt", [cell(7)], 40, 110, False),
    "barktile": ("bt", [cell(8)], 15, 15, False),
    "cloth": ("bt", [cell(9)], 15, 15, False),
    "bone": ("bt", [cell(10, 6, 4, 100, 236), cell(10, 124, 4, 220, 236)], 30, 16, False),
    "rust": ("bt", [cell(11, 120, 0, 238, 110), cell(11, 10, 130, 130, 238)], 30, 30, False),
    "dark": ("bt", [cell(2, 100, 60, 220, 200)], 30, 30, False),
})


# ================================================================ roofs: a lofted surface over crooked poles
class Roof:
    """Roof surface z(a, c): a = along the ridge, c = across. The ridge wanders and sags; between the poles the cover hangs through."""

    def __init__(self, ax, a0, a1, cl, cr, zl, zr, rc, rz, ov, ova, ribs, sag, arch=0.0):
        self.ax, self.a0, self.a1, self.edge, self.ez = ax, a0, a1, (cl, cr), (zl, zr)
        self.rc3, self.rz3, self.ov, self.ova, self.ribs, self.sag, self.arch = rc, rz, ov, ova, ribs, sag, arch
        self.lo, self.hi = a0 - ova, a1 + ova

    @staticmethod
    def _q(k, v):
        return k[0] * (1 - v) * (1 - 2 * v) + 4 * k[1] * v * (1 - v) + k[2] * v * (2 * v - 1)

    def ridge(self, a):
        v = (a - self.a0) / (self.a1 - self.a0)
        return self._q(self.rc3, v), self._q(self.rz3, v)

    def tmax(self, s, a):
        return 1 + self.ov / abs(self.edge[s > 0] - self.ridge(a)[0])

    def ct(self, s, t, a, sag=True):
        c, z = self.ridge(a)
        e, ez = self.edge[s > 0], self.ez[s > 0]
        z = z + (ez - z) * (t ** self.arch if self.arch and t > 0 else t)
        if sag:
            z -= self.sag * math.sin(math.pi * min(1.0, max(0.0, t))) * abs(math.sin(math.pi * self.ribs * (a - self.lo) / (self.hi - self.lo)))
        return c + (e - c) * t, z

    def at(self, s, t, a, dz=0.0, sag=True):
        c, z = self.ct(s, t, a, sag)
        return V((c, a, z + dz)) if self.ax == "y" else V((a, c, z + dz))

    def z(self, a, c):
        rc = self.ridge(a)[0]
        s = 1 if c > rc else -1
        return self.ct(s, (c - rc) / (self.edge[s > 0] - rc), a)[1]

    def rib_at(self, k):
        return self.lo + (self.hi - self.lo) * k / self.ribs


# ================================================================ model with orc parts
class Orc(W.House):
    def __init__(self, seed):
        super().__init__(seed)
        self.spots, self.ladders = [], []           # extra floor places for containers [(V, yaw)], climbable trusses

    def shift(self, d):
        super().shift(d)
        self.spots = [(p + V(d), yaw) for p, yaw in self.spots]
        self.ladders = [(p + V(d), s) for p, s in self.ladders]

    # ---- organic primitives
    def path(self, name, surf, pts, radii, n=8, caps=(True, True), flat=1.0):
        """Smooth tube along a polyline with a transported frame; flat < 1 squeezes the section."""
        pts = [V(p) for p in pts]
        z = (pts[1] - pts[0]).normalized()
        x = z.cross(V((0, 1, 0)))
        x = (x if x.length > 0.2 else z.cross(V((1, 0, 0)))).normalized()
        rings, ph = [], self.u(0, 1)
        for i, p in enumerate(pts):
            z = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
            x = (x - z * x.dot(z)).normalized()
            y = z.cross(x)
            rings.append([p + (x * math.cos(ph + math.tau * j / n) + y * flat * math.sin(ph + math.tau * j / n)) * radii[i] for j in range(n)])
        self.tube(name, surf, rings, caps)

    def horn(self, name, p0, p1, p2, r, surf="bone", n=8, seg=7):
        """Tusk along a quadratic Bezier (as tools/gen/ashlands.py), thick root, sharp tip."""
        self.path(name, surf, bez(p0, p1, p2, seg), [max(0.05, r * (1 - i / (seg - 1)) ** 0.7) for i in range(seg)], n)

    def spike(self, name, surf, a, b, r, n=5):
        self.path(name, surf, [a, b], [r, 0.05], n, (True, False))

    def stake(self, name, x, y, z0, z1, r, surf="log", lean=(0.0, 0.0), n=7, tip=1.5):
        """Upright pole with a hacked point."""
        dx, dy = lean
        q = lambda t: V((x + dx * t, y + dy * t, z0 + (z1 - z0) * t))  # noqa: E731
        k = 1 - min(0.5, tip * 1.6 * r / (z1 - z0))
        self.path(name, surf, [q(0), q(k), q(1)], [r * self.u(1.0, 1.1), r * self.u(0.88, 0.98), 0.06], n, (False, False))

    def lash(self, name, p, d, r, w=0.5, surf="rope", caps=(False, False)):
        """Rope or hide wrapping around a pole at p with direction d."""
        d = V(d).normalized()
        self.path(name, surf, [V(p) - d * w / 2, V(p) - d * w * 0.3, V(p) + d * w * 0.3, V(p) + d * w / 2], [r * 1.0, r * 1.17, r * 1.17, r * 1.0], 8, caps)

    def skull(self, name, m, s, nu=16, nv=11, horns=0.0, jaw=True, tusks=True):
        """Beast skull facing -y in the frame m, about 1.6 s wide: sockets and nose are sunk into the mesh."""
        eyes = [V((sx * 0.46, -0.86, 0.1)).normalized() for sx in (-1, 1)]
        nose, cheeks = V((0, -0.93, -0.3)).normalized(), [V((sx * 0.72, -0.6, -0.2)).normalized() for sx in (-1, 1)]
        brow = [V((sx * 0.42, -0.72, 0.5)).normalized() for sx in (-1, 1)]

        def pt(d):
            q = V((d.x * 0.8, d.y * 1.0, d.z * 0.85))
            if d.z < 0:
                q.x *= 1 + 0.42 * d.z
                if d.y < 0:
                    q.y -= 0.55 * min(0.6, -d.z) * -d.y
            for c in cheeks:
                q += c * 0.16 * max(0, 1 - d.angle(c) / 0.45)
            for c in brow:
                q += c * 0.16 * max(0, 1 - d.angle(c) / 0.4)
            for c in eyes:
                q -= c * 0.42 * max(0, min(1, 1.7 - d.angle(c) / 0.2))
            return q - nose * 0.35 * max(0, min(1, 1.5 - d.angle(nose) / 0.15))
        with self.at(m @ Matrix.Scale(s, 4)):
            p = self.part(name, "bone")
            dirs = [[V((math.sin(math.pi * i / nv) * math.sin(math.tau * j / nu), -math.sin(math.pi * i / nv) * math.cos(math.tau * j / nu), math.cos(math.pi * i / nv)))
                     for j in range(nu)] for i in range(nv + 1)]
            ids = [[self.vert(p, pt(d)) for d in r] if 0 < i < nv else [self.vert(p, pt(r[0]))] * nu for i, r in enumerate(dirs)]
            rects = {"bone": G.SURF["bone"][1][0]}
            for i in range(nv):
                for j in range(nu):
                    k = (j + 1) % nu
                    q = [(i, j), (i + 1, j), (i + 1, k), (i, k)]
                    if i == 0:
                        q = [(0, j), (1, j), (1, k)]
                    elif i == nv - 1:
                        q = [(i, j), (nv, j), (i, k)]
                    x0, y0, x1, y1 = rects["bone"]
                    self.face(p, [ids[a][b] for a, b in q], [(x0 + (x1 - x0) * G.tri(2 * (j + (b != j)), nu) / nu, y0 + (y1 - y0) * a / nv) for a, b in q])
            for c, sx in ((eyes[0], -1), (eyes[1], 1), (nose, 0)):                # dark funnels in the sunk places, eyes slanted
                f = V((c.x * 0.8, c.y, c.z * 0.85)) if sx else V((0, -1.08, -0.3))
                e1 = V((0, 0, 1)).cross(c).normalized()
                e2 = c.cross(e1)
                k = 9 if sx else 3
                rim, mid = [], []
                for j in range(k):
                    a = math.tau * j / k + (math.pi / 2 if not sx else 0)
                    u, w = (0.3 * math.cos(a), 0.22 * math.sin(a)) if sx else (0.13 * math.cos(a), 0.19 * math.sin(a))
                    w = min(w, 0.13) if sx else w
                    w += sx * 0.32 * u
                    rim.append(f + e1 * u + e2 * w + c * 0.06)
                    mid.append(f + e1 * u * 0.55 + e2 * w * 0.55 - c * 0.12)
                for j in range(k):
                    j1 = (j + 1) % k
                    self.poly(name, "dark", [rim[j], rim[j1], mid[j1], mid[j]], c)
                    self.poly(name, "dark", [mid[j], mid[j1], f - c * 0.16], c)
            for i in range(6):                                                   # upper teeth
                a = -0.62 + 1.24 * i / 5
                self.spike(name, "bone", (math.sin(a) * 0.5, -0.42 - math.cos(a) * 0.52, -0.6), (math.sin(a) * 0.5, -0.45 - math.cos(a) * 0.55, -0.98), 0.09, 4)
            if jaw:
                self.path(name, "bone", [(-0.6, 0.0, -0.75), (-0.5, -0.65, -1.12), (0, -1.05, -1.2), (0.5, -0.65, -1.12), (0.6, 0.0, -0.75)], [0.13, 0.17, 0.2, 0.17, 0.13], 6)
            if tusks:
                for sx in (-1, 1):
                    self.horn(name, (sx * 0.42, -0.85, -1.1), (sx * 0.75, -1.35, -0.85), (sx * 0.62, -1.3, -0.1), 0.15, n=6, seg=5)
            if horns:
                for sx in (-1, 1):
                    self.horn(name, (sx * 0.6, -0.05, 0.45), (sx * (0.9 + horns), 0.0, 0.4), (sx * (0.75 + horns), -0.35, 0.9 + horns), 0.27, "dark", 7, 7)

    def trophy(self, x, y, z0, h, s=0.55, lean=(0.0, 0.0), horns=0.7):
        """Skull on a stake."""
        self.stake("bone", x, y, z0, z0 + h, 0.2, lean=lean, n=6)
        self.skull("bone", T(x + lean[0] * 0.93, y + lean[1] * 0.93 - 0.1, z0 + h - 0.5 * s, self.u(-14, 14)), s, 10, 7, horns=horns, tusks=False)
        self.lash("bone", (x + lean[0] * 0.75, y + lean[1] * 0.75, z0 + h * 0.75), (lean[0], lean[1], h), 0.2)
        self.col("trophy", (x + lean[0] / 2, y + lean[1] / 2, z0 + h / 2), (0.6, 0.6, h))

    def banner(self, x, y, z, w, ln, emblem=True, rz=0.0, bar=True):
        """Torn red war cloth hanging from a bar at height z; skull sign painted in bone white. Faces -y."""
        with self.at(T(x, y, z, rz)):
            nx, nz, ph = 6, 7, self.u(0, 6)
            cut = [self.u(0.0, 0.7) + (0.0 if i % 2 else 1.3) for i in range(nx + 1)]

            def at(u, v, o=0.0):                                                # u -1..1, v 0..1 downwards
                k = (u + 1) / 2 * nx
                i = min(nx - 1, int(k))
                e = cut[i] + (cut[i + 1] - cut[i]) * (k - i)
                wav = 0.2 * v * math.sin(2.6 * u + ph + 2 * v) + 0.12 * v * math.sin(6 * v + ph)
                return V((u * w / 2 * (1 - 0.08 * v) + 0.1 * v * math.sin(ph), wav - o, -v * (ln - e)))
            x0, y0, _x, _y = G.SURF["cloth"][1][0]
            for sg in (1, -1):
                p = self.part("cloth", "cloth")
                ids = [[self.vert(p, at(-1 + 2 * i / nx, j / nz, sg * 0.05)) for i in range(nx + 1)] for j in range(nz + 1)]
                for j in range(nz):
                    for i in range(nx):
                        q = [(j, i), (j + 1, i), (j + 1, i + 1), (j, i + 1)]
                        q = q if sg > 0 else q[::-1]
                        self.face(p, [ids[a][b] for a, b in q], [(x0 + 235 * b / nx * min(1, w / 3), y0 + 235 * a / nz) for a, b in q])
            if emblem:
                k = w * 0.40
                vc, vs = 0.42, k / ln
                P = lambda pts, s="bone", o=0.09: self.poly("cloth", s, [at(px * 0.8, vc - pz * vs, o) for px, pz in pts], (0, -1, 0))  # noqa: E731
                P([(-0.75, 0.1), (0.75, 0.1), (0.6, 0.75), (-0.6, 0.75)])
                P([(-0.75, 0.1), (-0.42, -0.45), (0.42, -0.45), (0.75, 0.1)])
                P([(-0.36, -0.42), (0.36, -0.42), (0.28, -0.85), (-0.28, -0.85)])
                for sx in (-1, 1):
                    P([(sx * 0.12, 0.05), (sx * 0.58, 0.32), (sx * 0.45, -0.12)], "dark", 0.13)
                    P([(sx * 0.4, -0.75), (sx * 0.62, -0.6), (sx * 1.0, 0.1)], "bone", 0.13)
                P([(-0.1, -0.35), (0.1, -0.35), (0, -0.1)], "dark", 0.13)
            if bar:
                self.log("cloth", "log", (-w / 2 - 0.7, 0, 0.1), (w / 2 + 0.7, 0, 0.1 + self.u(-.15, .15)), 0.17, n=6)
                for sx in (-1, 1):
                    self.lash("cloth", (sx * w * 0.42, 0, 0.08), (1, 0, 0), 0.2, 0.3)

    def patch_iron(self, x, y, z, w, ht, out=-1, axis="y", rot=0.0):
        """Rusty riveted plate nailed on a wall; axis = wall normal."""
        m = Matrix.Translation((x, y, z)) @ Matrix.Rotation(0 if axis == "y" else math.pi / 2, 4, "Z") @ Matrix.Rotation(rot, 4, "Y")
        with self.at(m):
            self.box("iron", "rust", (0, 0, 0), (w, 0.16, ht), jit=0.09)
            for sx in (-1, 1):
                for sz in (-1, 1):
                    self.spike("iron", "iron", (sx * (w / 2 - 0.3), 0, sz * (ht / 2 - 0.3)), (sx * (w / 2 - 0.3), out * 0.32 * (1 if axis == "y" else -1), sz * (ht / 2 - 0.3)), 0.17, 5)

    # ---- walls
    def wall(self, along, fixed, a0, a1, top, out, r=0.62, holes=(), windows=(), style="stakes", name="wall", drop=0.45):
        """Board wall up to the roof line top(a) with a crude outer skin; doors = holes (open to walk), windows = barred openings (solid)."""
        allh = [*holes, *windows]
        P = (lambda a, n, z: V((a, fixed + n, z))) if along == "x" else (lambda a, n, z: V((fixed + n, a, z)))
        nrm = V((0, 1, 0)) if along == "x" else V((1, 0, 0))
        k = max(2, round((a1 - a0) / 1.5))
        cuts = sorted({round(v, 4) for v in [a0 + (a1 - a0) * i / k for i in range(k + 1)] + [q for h in allh for q in h[:2]]})
        for a, b in zip(cuts, cuts[1:]):
            if b - a < 0.02:
                continue
            m, segs = (a + b) / 2, [(0.05, None)]
            for h in allh:
                if h[0] < m < h[1]:
                    segs = [s for p, q in segs for s in ((p, h[2]), (h[3], q)) if s[0] < (s[1] if s[1] is not None else 99) - 0.06]
            for p, q in segs:
                rect = self.rng.choice(G.SURF["weathdark"][1])
                za, zb = (top(a) + 0.12, top(b) + 0.12) if q is None else (q, q)
                for sg in (-1, 1):
                    self.poly("walls", "weathdark", [P(a - 0.012, sg * 0.16, p), P(b + 0.012, sg * 0.16, p), P(b + 0.012, sg * 0.16, zb), P(a - 0.012, sg * 0.16, za)], nrm * sg, (0, 0, 1), rect)
        zmin = min(top(a) for a in cuts)
        self.wall_note(along, fixed, a0, a1, 0.05, max(zmin, 3.0) if zmin > 3 else zmin, allh, 1.5)
        if style == "stakes":                                                    # upright split trunks of uneven thickness
            a = a0 + r * 0.4
            while a < a1 - r * 0.2:
                rr = r * self.u(0.8, 1.15)
                z1, segs = min(top(max(a0, a - rr)), top(min(a1, a + rr))) - drop - self.u(0, 0.5), None
                segs = [(0.0, z1)]
                for h in allh:
                    if h[0] - rr * 0.9 < a < h[1] + rr * 0.9:
                        segs = [s for p, q in segs for s in ((p, min(q, h[2] - 0.3)), (max(p, h[3] + 0.8), q)) if s[1] - s[0] > 0.5]
                for p, q in segs:
                    self.log("skin", "log", P(a, out * (0.16 + rr * 0.55), p), P(a + self.u(-.12, .12), out * (0.16 + rr * 0.55) + self.u(-.06, .06), q), rr, rr * self.u(0.85, 1.0), n=7, bow=0.0, mid=0, caps=(False, True), end="end")
                a += rr * 1.85
        else:                                                                    # scavenged planks nailed on across, never level
            z, zt = 0.75, max(top(a) for a in cuts)
            while z < zt - 0.6:
                ht = self.u(1.0, 1.9)
                run = [a for a in (a0 + (a1 - a0) * i / 40 for i in range(41)) if top(a) > z + ht * 0.5 + 0.6]
                if not run or run[-1] - run[0] < 1.5:
                    break
                iv = [(min(run), max(run))]
                for h in allh:
                    if z + ht / 2 > h[2] - 0.2 and z - ht / 2 < h[3] + 0.7:
                        iv = [s for p, q in iv for s in ((p, min(q, h[0] - 0.7)), (max(p, h[1] + 0.7), q)) if s[1] - s[0] > 0.8]
                for p, q in iv:
                    n = max(1, round((q - p) / 7.0))
                    for i in range(n):
                        b0, b1 = p + (q - p) * i / n, p + (q - p) * (i + 1) / n
                        c = P((b0 + b1) / 2, out * (0.32 + 0.09 * (i % 2)), z)
                        size = (b1 - b0 + self.u(0, 0.35), 0.3, ht) if along == "x" else (0.3, b1 - b0 + self.u(0, 0.35), ht)
                        tilt = self.u(-0.035, 0.035)
                        self.box("skin", self.rng.choice(("log", "weathdark", "weathdark", "raw")), c, size, rot=(0, tilt, 0) if along == "x" else (tilt, 0, 0), jit=0.09)
                z += ht * 0.93
        solid = [h for h in holes]
        self.col_wall(name, along, fixed, a0 - 0.3, a1 + 0.3, 0, zmin, 1.1, solid)
        if zt_max(top, cuts) > zmin + 1.5:                                       # stepped boxes in the gable
            n = max(3, round((a1 - a0) / 2.6))
            for i in range(n):
                p, q = a0 + (a1 - a0) * i / n, a0 + (a1 - a0) * (i + 1) / n
                lo = max([zmin] + [h[3] for h in holes if h[0] < q and h[1] > p])
                hi = min(top(p), top(q), top((p + q) / 2))
                if hi - lo > 0.4:
                    c, s = ((p + q) / 2, fixed), (q - p, 1.1)
                    self.col(f"{name} gable {i + 1}", (*(c if along == "x" else c[::-1]), (lo + hi) / 2), (*(s if along == "x" else s[::-1]), hi - lo))
        for h in windows:                                                        # crooked iron bars
            self.box("frames", "raw", P((h[0] + h[1]) / 2, out * 0.35, h[3] + 0.3), (h[1] - h[0] + 1.6, 1.0, 0.7) if along == "x" else (1.0, h[1] - h[0] + 1.6, 0.7), jit=0.09)
            self.box("frames", "raw", P((h[0] + h[1]) / 2, out * 0.35, h[2] - 0.3), (h[1] - h[0] + 1.3, 1.0, 0.6) if along == "x" else (1.0, h[1] - h[0] + 1.3, 0.6), jit=0.09)
            for e in (h[0] - 0.25, h[1] + 0.25):
                self.box("frames", "raw", P(e, out * 0.35, (h[2] + h[3]) / 2), (0.6, 0.95, h[3] - h[2] + 0.3) if along == "x" else (0.95, 0.6, h[3] - h[2] + 0.3), jit=0.06)
            for i in range(3):
                a = h[0] + (h[1] - h[0]) * (i + 1) / 4
                self.log("frames", "iron", P(a + self.u(-.12, .12), 0, h[2] - 0.1), P(a + self.u(-.12, .12), 0, h[3] + 0.1), 0.13, n=6, bow=0, end="iron", mid=0)

    # ---- roofs
    def cover(self, R, surf="tile", off=0.05, thick=0.28, a=None, t=(0.0, None), rows=6, rag=0.35, step=2.3, sides=(-1, 1), part="roof", col=False):
        """Hide, cloth or bark skin on the loft: outer and inner face, closed ragged borders."""
        a0, a1 = a or (R.lo, R.hi)
        n = max(2, round((a1 - a0) / step))
        if (a0, a1) == (R.lo, R.hi):
            n = max(n, 2 * R.ribs)
            n += n % 2 if n < 2.5 * R.ribs else 0
        x0, y0 = G.SURF[surf][1][0][:2]
        sh, sv = self.rng.randrange(12), self.rng.randrange(8)
        rj = [self.u(-rag, rag) for _ in range(rows + 1)], [self.u(-rag, rag) for _ in range(rows + 1)]
        for s in sides:
            p = self.part(part, surf)
            grid = {0: [], 1: []}
            for i in range(n + 1):
                aa = a0 + (a1 - a0) * i / n
                t1 = R.tmax(s, aa) if t[1] is None else t[1]
                t1 += self.u(-1, 1) * rag / 9
                col_ = {0: [], 1: []}
                for j in range(rows + 1):
                    tt = t[0] + (t1 - t[0]) * j / rows
                    e = rj[0][j] if i == 0 else rj[1][j] if i == n else 0.0
                    for k in (0, 1):
                        col_[k].append(self.vert(p, R.at(s, tt, aa + e, off + (thick if k == 0 else 0.0))))
                for k in (0, 1):
                    grid[k].append(col_[k])

            def px(i, j):
                return (x0 + G.tri(i + sh, 4) * 60, y0 + G.tri(j + sv, 3) * 80)
            flip = (s > 0) == (R.ax == "y")                                     # orientation of the outer face
            for i in range(n):
                for j in range(rows):
                    q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
                    for k in (0, 1):
                        w = q if (k == 0) != flip else q[::-1]
                        self.face(p, [grid[k][a_][b_] for a_, b_ in w], [px(*v) for v in w])
            rim = [[(i, rows) for i in range(n + 1)], [(0, j) for j in range(rows + 1)], [(n, j) for j in range(rows + 1)]] + ([[(i, 0) for i in range(n + 1)]] if t[0] > 0 else [])
            cen = sum((p.co[v] for r in grid[0] for v in r), V()) / ((n + 1) * (rows + 1))
            inv = self.M.inverted()
            for e in rim:
                for u, v in zip(e, e[1:]):
                    pts = [inv @ p.co[grid[k][q[0]][q[1]]] for k, q in ((0, u), (0, v), (1, v), (1, u))]
                    self._poly(p, surf, pts, sum(pts, V()) / 4 - inv @ cen)
        if col:
            self.col_roof(R, off + thick)

    def col_roof(self, R, th=0.5):
        """Tilted boxes: per side two along the slope (three for an arch), two along the ridge."""
        nt = 3 if R.arch else 1 if R.sag < 0.5 else 2
        for s in (-1, 1):
            for i in range(2):
                a, b = R.lo + (R.hi - R.lo) * i / 2, R.lo + (R.hi - R.lo) * (i + 1) / 2
                for j in range(nt):
                    m = (a + b) / 2
                    t0, t1 = R.tmax(s, m) * j / nt, R.tmax(s, m) * (j + 1) / nt
                    q = [R.at(s, t, x, 0.1) for x, t in ((a, t0), (b, t0), (b, t1), (a, t1))]
                    e, f = ((q[1] + q[2]) - (q[0] + q[3])) / 2, ((q[2] + q[3]) - (q[0] + q[1])) / 2
                    x = e.normalized()
                    f -= x * f.dot(x)
                    y = f.normalized()
                    z = x.cross(y)
                    if z.z < 0:
                        y, z = -y, -z
                    mat = Matrix((x, y, z)).transposed().to_4x4()
                    mat.translation = sum(q, V()) / 4 + z * th / 2
                    self.boxes.append(dict(name="roof", m=self.M @ mat, size=V((e.length, f.length, th + 0.3))))

    def slabs(self, R, rows, pals=("log", "log", "weathdark", "raw"), wid=(1.3, 2.9), off=0.3):
        """Hacked bark slabs and old planks in rough overlapping courses."""
        for s in (-1, 1):
            for r in range(rows):
                a = R.lo - self.u(0, 0.4)
                while a < R.hi - 0.2:
                    w = self.u(*wid)
                    b = min(R.hi + self.u(0, 0.35), a + w)
                    m = (a + b) / 2
                    tm = R.tmax(s, min(R.hi, max(R.lo, m)))
                    lo, hi = tm * (r + 1) / rows + self.u(-0.015, 0.035), max(0.0, tm * r / rows - 0.05)
                    h1, sk = off + 0.42 + self.u(-0.08, 0.16), self.u(-0.02, 0.02)
                    A, B, C, D = (R.at(s, hi, a + .04, off), R.at(s, hi, b - .04, off), R.at(s, lo + sk, b - .04, h1), R.at(s, lo - sk, a + .04, h1))
                    surf = self.rng.choice(pals)
                    rect = self.rng.choice(G.SURF[surf][1])
                    dn = (C + D - A - B).normalized()
                    side = (B - A).normalized()
                    f = V((0, 0, -0.36))
                    self.poly("roof", surf, [A, B, C, D], (0, 0, 1), dn, rect)
                    self.poly("roof", surf, [D, C, C + f, D + f], dn, side, rect)
                    self.poly("roof", surf, [A, D, D + f], -side, dn, rect)
                    self.poly("roof", surf, [B, C, C + f], side, dn, rect)
                    a = b

    def poles(self, R, r=0.32, ext=(1.6, 3.4), ks=None, tail=0.5, surf="log", tipbone=()):
        """Crooked rafter pairs crossing above the ridge; seen from inside and as a row of horns outside."""
        for k in ks if ks is not None else range(R.ribs + 1):
            a = R.rib_at(k)
            a = min(R.hi - 0.35, max(R.lo + 0.35, a))
            for s in (-1, 1):
                rr = r * self.u(0.9, 1.15)
                p, q = R.at(s, 1 + tail / 8, a + s * rr * 0.7, 0, False), R.at(s, 0.0, a + s * rr * 0.7, 0, False)
                dn = V((0, 0, -(rr * 1.15 + 0.1) * (q - p).length / math.hypot(q.x - p.x, q.y - p.y)))
                p, q = p + dn, q + dn
                d = (q - p).normalized()
                tip = q + d * self.u(*ext) + V((self.u(-.25, .25), self.u(-.25, .25), 0))
                self.path("rafters", surf, [p, p.lerp(q, 0.5) + V((0, 0, -0.05)), q, tip], [rr * 1.1, rr, rr * 0.9, 0.09], 7, (True, False))
                if k in tipbone:
                    self.horn("rafters", tip - d * 1.1, tip + d * 0.7, tip + d * 1.6 + V((-s * 0.2, -0.9, 0.5)) if R.ax == "y" else tip + d * 1.5, 0.3, n=6, seg=5)
            c = R.at(1, 0.0, a, -0.2, False)
            self.lash("rafters", c + V((0, 0, 0.45)), (0, 0, 1), r * 1.55, 0.8, caps=(True, True))

    def ribs(self, R, r=0.5, ks=None):
        """Giant beast ribs outside over an arched roof."""
        for k in ks if ks is not None else range(R.ribs + 1):
            a = min(R.hi - 0.3, max(R.lo + 0.3, R.rib_at(k)))
            for s in (-1, 1):
                pts = [R.at(s, t, a + s * 0.12, 0.6 + r * (0.5 + 1.3 * t)) for t in (0.02, 0.25, 0.45, 0.64, 0.8, 0.92, 1.0)]
                foot = R.at(s, 1.0, a, 0)
                foot.z = 0.0
                n = V((s, 0, 0)) if R.ax == "y" else V((0, s, 0))
                pts = [q + n * 0.5 * i / 6 for i, q in enumerate(pts)] + [foot + n * 0.9]
                self.path("bone", "bone", pts, [r * f for f in (0.75, 0.95, 1.05, 1.1, 1.05, 0.95, 0.8, 0.5)], 8)

    def spine(self, R, n, s=0.6):
        """Vertebrae with spines along the ridge."""
        for i in range(n):
            a = R.lo + 0.6 + (R.hi - R.lo - 1.2) * i / (n - 1)
            p = R.at(1, 0.0, a, 0.55)
            d = V((0, 1, 0)) if R.ax == "y" else V((1, 0, 0))
            self.path("bone", "bone", [p - d * s * 0.7, p - d * s * 0.3, p + d * s * 0.3, p + d * s * 0.7], [s * 0.85, s * 0.6, s * 0.6, s * 0.85], 7)
            self.spike("bone", "bone", p, p + V((0, 0, s * self.u(2.0, 3.0))) + d * s * 0.7, s * 0.42, 6)

    def ragged(self, R, spots, size=(3.4, 0.4), surf="tile"):
        """Extra hides thrown over the roof, pegged with bone pins: spots = [(side, a, t)]."""
        for s, a, t in spots:
            w, dt = size[0] * self.u(0.85, 1.2), size[1] * self.u(0.85, 1.15)
            a0, a1, t0, t1 = max(R.lo + 0.3, a - w / 2), min(R.hi - 0.3, a + w / 2), max(0.02, t - dt / 2), t + dt / 2
            self.cover(R, surf, 0.78, 0.12, (a0, a1), (t0, t1), 4, 0.35, 1.1, (s,), "patches")
            for aa, tt in ((a0 + .3, t0 + .02), (a1 - .3, t0 + .02), (a0 + .3, t1 - .04), (a1 - .3, t1 - .04), ((a0 + a1) / 2, t1 - .03)):
                p = R.at(s, tt, aa, 0.85)
                self.spike("patches", "bone", p - V((0, 0, 0.3)), p + V((self.u(-.2, .2), self.u(-.2, .2), 0.75)), 0.13, 5)

    # ---- doors
    def doorway(self, cx, y, deep=1.7, surf="log"):
        """Crooked trunk frame around the clear opening 9.0 x 11.4."""
        x0, x1 = cx - DOOR_W / 2, cx + DOOR_W / 2
        for x, s in ((x0, -1), (x1, 1)):
            r = 0.62
            self.log("frames", surf, (x + s * (r + 0.1), y - 0.1, 0), (x + s * (r + 0.06), y - 0.1, DOOR_TOP + 1.2), r, r * 0.92, n=9, bow=0, noise=0.02, mid=0, end="end")
            for z in (2.4, 7.4):
                self.lash("frames", (x + s * (r + 0.1), y - 0.1, z), (0, 0, 1), r * 0.92, 0.6)
        self.log("frames", surf, (x0 - 2.0, y - 0.25, DOOR_TOP + 0.75), (x1 + 2.1, y - 0.2, DOOR_TOP + 0.95), 0.68, 0.6, n=9, bow=0, noise=0.03, end="end")
        self.box("frames", "raw", (cx, y, FLOOR - 0.22), (DOOR_W, deep, 0.44))
        return x0, x1

    def double_door(self, x0, y):
        self._open("door", "Door", [dict(asset="door-l", at=V((x0 + 0.05, y, FLOOR + 0.05)), axis="up", sign=-1),
                                    dict(asset="door-r", at=V((x0 + DOOR_W - 0.05, y, FLOOR + 0.05)), axis="up", sign=1)],
                   (x0 + DOOR_W / 2, y, FLOOR + 0.05 + LEAF_H / 2), (DOOR_W, 0.8, LEAF_H), 100)

    # ---- interior
    def fur_bed(self, x, y, rz=0.0, z=FLOOR):
        with self.at(T(x, y, z, rz)):
            for sy in (-1, 1):
                self.log("furniture", "log", (-3.0, sy * 1.35, 0.42), (3.0, sy * 1.35, 0.42), 0.4, n=7, bow=0.05, mid=0, end="end")
            for sx in (-1, 1):
                self.log("furniture", "log", (sx * 2.8, -1.6, 0.55), (sx * 2.8, 1.6, 0.55), 0.36, n=7, bow=0, mid=0, end="end")
            self.box("furniture", "hide", (0, 0, 0.62), (5.6, 2.8, 0.3), jit=0.04)
            self.mound("furniture", "hide", (0, 0, 0.7), 2.9, 1.35, 0.5, 14, 3, 0.1, x)
            self.mound("furniture", "hay", (-2.0, 0, 0.95), 0.8, 1.1, 0.55, 10, 2, 0.1, y)
            self.col("bed", (0, 0, 0.6), (6.3, 3.1, 1.2))

    def rack(self, x, y, rz=0.0, z=FLOOR):
        """Weapon rack against a wall: cleavers, spears, spiked club."""
        with self.at(T(x, y, z, rz)):
            for sx in (-1, 1):
                self.log("furniture", "log", (sx * 2.2, 0.2, 0), (sx * 2.15, 0.35, 5.2), 0.22, n=6, mid=0, end="end")
            for zz in (1.4, 4.2):
                self.log("furniture", "log", (-2.6, 0.2, zz), (2.6, 0.25, zz + 0.1), 0.17, n=6, mid=0, end="end")
            for i, xx in enumerate((-1.6, -0.6, 0.45, 1.5)):
                self.log("furniture", "raw", (xx, -0.35, 0.05), (xx + self.u(-.15, .15), 0.0, 6.3 if i % 2 else 5.0), 0.1, n=6, mid=0, bow=0)
                if i % 2:
                    self.path("furniture", "iron", [(xx, 0, 6.1), (xx, 0.02, 6.6), (xx + 0.05, 0.05, 7.7)], [0.1, 0.32, 0.05], 5, flat=0.35)
                else:
                    self.box("furniture", "rust", (xx + 0.45, -0.05, 4.7), (1.1, 0.14, 1.5), rot=(0, 0.12, 0), jit=0.05)
            self.col("weapon rack", (0, 0, 2.6), (5.2, 1.0, 5.2))

    def stretched(self, x, y, z, w, ht, rz=0.0, surf="tile"):
        """Hide laced into a pole frame, hung on a wall; faces -y."""
        with self.at(T(x, y, z, rz)):
            for sx in (-1, 1):
                self.log("furniture", "log", (sx * w / 2, 0, -ht / 2 - 0.5), (sx * w / 2 * 0.94, 0, ht / 2 + 0.6), 0.16, n=6, mid=0, end="end")
            for sz in (-1, 1):
                self.log("furniture", "log", (-w / 2 - 0.6, -0.1, sz * ht / 2), (w / 2 + 0.6, -0.1, sz * ht / 2 + 0.15), 0.15, n=6, mid=0, end="end")
            k = [(-.40, -.38), (-.22, -.43), (0, -.34), (.25, -.44), (.41, -.36), (.33, 0), (.42, .38), (.2, .42), (0, .36), (-.24, .43), (-.41, .39), (-.34, .05)]
            q = [V((a * w, -0.12, b * ht)) for a, b in k]
            for i in range(12):
                self.poly("furniture", surf, [V((0, -0.2, 0)), q[i], q[(i + 1) % 12]], (0, -1, 0), (0, 0, 1))
            for i in (0, 1, 3, 4, 6, 7, 9, 10):
                e = V((max(-w / 2, min(w / 2, q[i].x * 1.35)), -0.1, math.copysign(ht / 2, q[i].z)))
                self.rod("furniture", "raw", q[i], e, 0.05)

    def heap(self, x, y, z=FLOOR, n=6):
        """Bone heap with a skull on it."""
        for _ in range(n):
            a, q = self.u(0, 6.28), V((x + self.u(-.9, .9), y + self.u(-.7, .7), z + self.u(0.12, 0.45)))
            d = V((math.cos(a), math.sin(a), self.u(-.1, .25))) * self.u(0.6, 1.1)
            self.path("bone", "bone", [q - d, q - d * 0.7, q + d * 0.7, q + d], [0.17, 0.09, 0.09, 0.17], 5)
        self.skull("bone", T(x, y, z + 0.85, self.u(-40, 40)), 0.5, 10, 7, tusks=False, jaw=False)

    def sacks(self, x, y, z=FLOOR):
        for dx, dy, s in ((0, 0, 1.15), (1.7, 0.3, 0.95), (0.8, -1.2, 0.85)):
            r = s
            self.lathe("furniture", "hide", (x + dx, y + dy, z), [(0, r * 0.8), (r * 0.35, r), (r * 1.1, r * 0.85), (r * 1.6, r * 0.35), (r * 1.7, r * 0.22), (r * 2.0, r * 0.42)], n=9, jit=0.1)
            self.lash("furniture", (x + dx, y + dy, z + r * 1.68), (0, 0, 1), r * 0.24, 0.2)
        self.col("sacks", (x + 0.8, y - 0.3, z + 1.0), (3.6, 3.0, 2.0))

    def post(self, x, y, h, r=0.7, skulls=True):
        """Roof trunk with a trophy."""
        self.log("rafters", "log", (x, y, 0), (x + self.u(-.3, .3), y + self.u(-.3, .3), h), r, r * 0.8, n=9, bow=0.2, end="end")
        self.lash("rafters", (x, y, h * 0.72), (0, 0, 1), r * 0.95, 0.8)
        if skulls:
            self.skull("bone", T(x, y - r - 0.15, 7.4, 0), 0.6, 10, 7, horns=0.8, tusks=False)
        self.col("post", (x, y, h / 2), (r * 1.8, r * 1.8, h))

    def abatis(self, pts, ln=4.6, r=0.3, tilt=0.55):
        """Sharpened stakes leaning outwards: pts = [(x, y, dirx, diry)]."""
        for x, y, dx, dy in pts:
            h = ln * self.u(0.85, 1.15)
            self.stake("spikes", x, y, 0, h, r * self.u(0.85, 1.15), lean=(dx * h * tilt, dy * h * tilt), n=6)


def zt_max(top, cuts):
    return max(top(a) for a in cuts)


def finish(h, cx, yf, chest, spots=()):
    h.door, h.chest = V((cx, yf - 3.0, 0)), V((*chest, FLOOR))
    h.spots = [(V((x, y, FLOOR)), yaw) for x, y, yaw in spots]
    return h


# ================================================================ the modules
def long_hut():
    """Long hut of a warband: trunk walls, bark slab roof with a sagging ridge and thrown-over hides, tusk gate on the long side."""
    h = Orc(101)
    Wd, D, cx = 37.0, 15.4, -3.0
    R = Roof("x", -Wd / 2, Wd / 2, -D / 2, D / 2, 14.7, 8.6, (0.6, -0.4, 1.0), (23.6, 20.2, 25.0), 1.35, 2.2, 7, 0.35)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda a: R.z(a, -D / 2), -1, 0.72, door, [(8.0, 10.8, 6.4, 9.0), (-16.2, -13.8, 6.8, 9.2)], name="wall front", drop=1.6)
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda a: R.z(a, D / 2), 1, 0.72, name="wall back", drop=2.1)
    for s, nm in ((-1, "wall left"), (1, "wall right")):
        h.wall("y", s * Wd / 2, -D / 2, D / 2, lambda c, s=s: R.z(s * Wd / 2, c), s, 0.7, style="planks", name=nm)
    x0, _x1 = h.doorway(cx, -D / 2)
    h.double_door(x0, -D / 2 - 1.05)
    h.cover(R, "barktile", 0.0, 0.25, rows=4, rag=0.15, step=3.2, col=True)
    h.slabs(R, 6)
    h.poles(R, 0.36, (2.0, 4.2), tipbone=(0, 7))
    h.ragged(R, [(-1, 11.5, 0.6), (-1, -14.5, 0.5), (1, 2, 0.5), (1, -12, 0.6), (-1, 4.5, 0.32)], (5.0, 0.5))
    h.ragged(R, [(-1, 15.8, 0.35)], (3.4, 0.6), "cloth")
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    y = -D / 2 - 2.3                                                             # tusk gate
    for s in (-1, 1):
        h.horn("bone", (cx + s * 7.4, y, -0.05), (cx + s * 12.0, y - 0.5, 10.0), (cx + s * 1.0, y + 0.2, 18.6), 1.15, n=10, seg=11)
        h.col("tusk", (cx + s * 7.9, y, 4), (1.9, 1.9, 8))
        for z, dx in ((1.6, 7.85), (3.0, 8.2)):
            h.lash("bone", (cx + s * dx, y, z), (s * 0.3, 0, 1), 1.02, 0.7)
        h.box("skin", "rock", (cx + s * 7.5, y, 0.35), (2.7, 2.3, 0.9), rot=(0, 0, s * 0.3), jit=0.2)
    h.skull("bone", T(cx, y + 0.45, 16.4), 1.75, horns=1.3)
    h.banner(3.7, -D / 2 - 1.75, 12.6, 3.0, 7.4)
    h.banner(-17.0 + 5.6, -D / 2 - 1.75, 12.4, 2.4, 6.2, False)
    h.abatis([(x, -D / 2 - 1.5, 0, -1) for x in (13.0, 14.4, 15.8, 17.2)], 4.2, tilt=0.45)
    h.trophy(18.6, -D / 2 - 2.0, 0, 7.6, 0.62)
    h.trophy(-18.2, -D / 2 - 2.0, 0, 6.6, 0.55, (0.3, 0))
    for x in (-9.5, 9.0):
        h.post(x, 3.7, R.z(x, 3.7))
    h.fire_ring(3.2, 3.6, FLOOR, 1.7)
    for x, yy, r in ((7.6, -5.4, 0), (14.6, -5.4, 0), (-14.8, 5.3, 0), (-5.2, 5.5, 0), (-14.8, -5.3, 0)):
        h.fur_bed(x, yy, r)
    h.table(-14.4, 0.0, FLOOR, 90, 4.6)
    h.stool(-11.6, 0.6, FLOOR)
    h.rack(9.6, 6.6)
    h.heap(16.8, 0.0)
    h.stretched(1.2, D / 2 - 0.45, 5.6, 4.6, 3.6)
    h.stretched(Wd / 2 - 0.5, -1.0, 7.0, 5.0, 4.6, -90)
    h.banner(-Wd / 2 + 0.6, 0.0, 11.0, 3.0, 6.5, rz=90)
    return finish(h, cx, y - 0.6, (15.0, 4.8), [(-9.0, -5.6, 180), (-0.6, 5.3, 0)])


def loot_hut():
    """Loot hut: squat strongbox of scavenged planks and rusty plates, iron-bound door, ring of outward spikes."""
    h = Orc(202)
    Wd, D, cx = 15.8, 12.4, 0.0
    R = Roof("y", -D / 2, D / 2, -Wd / 2, Wd / 2, 10.6, 12.6, (1.4, 0.4, 1.8), (21.4, 18.8, 20.2), 1.2, 1.7, 5, 0.25)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda c: R.z(-D / 2, c), -1, holes=door, style="planks", name="wall front")
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda c: R.z(D / 2, c), 1, 0.7, name="wall back")
    h.wall("y", -Wd / 2, -D / 2, D / 2, lambda a: R.z(a, -Wd / 2), -1, style="planks", name="wall left")
    h.wall("y", Wd / 2, -D / 2, D / 2, lambda a: R.z(a, Wd / 2), 1, windows=[(-1.4, 1.4, 6.4, 8.8)], style="planks", name="wall right")
    for sx in (-1, 1):
        for sy in (-1, 1):
            top = {(-1, -1): 18.6, (1, -1): 21.4, (-1, 1): 15.6, (1, 1): 17.4}[(sx, sy)]     # corner trunks run on above the eaves as spikes
            h.stake("frames", sx * (Wd / 2 + 0.35), sy * (D / 2 + 0.35), 0, top, 0.85, lean=(sx * 0.7, sy * 0.2), n=8)
    x0, _ = h.doorway(cx, -D / 2)
    h.door_leaf("door-iron", x0, -D / 2 - 1.05, FLOOR + 0.05)
    h.cover(R, "barktile", 0.0, 0.25, rows=4, rag=0.12, step=2.6, col=True)
    h.slabs(R, 5, ("log", "weathdark", "weathdark", "rust"))
    h.poles(R, 0.36, (2.4, 4.4), tipbone=(0, 5))
    h.ragged(R, [(-1, 0.5, 0.55), (1, 2.6, 0.5)], (4.4, 0.5))
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    for x, z, w, t, r in ((-6.6, 3.2, 2.3, 2.8, 0.1), (6.5, 7.6, 2.2, 3.0, -0.12), (6.7, 2.2, 1.9, 2.0, 0.2), (-2.6, 14.6, 3.0, 2.0, 0.06)):
        h.patch_iron(x, -D / 2 - 0.62, z, w, t, rot=r)
    for s in (-1, 1):
        h.patch_iron(s * (Wd / 2 + 0.6), 2.9, 4.8, 3.2, 3.0, s, "x", 0.08 * s)
        h.abatis([(s * (Wd / 2 + 0.8), y, s, 0) for y in (-4.9, -3.4, -1.9, -0.4, 1.1, 2.6, 4.1, 5.4)], 5.2, 0.36, tilt=0.3)
        h.col("spikes", (s * (Wd / 2 + 1.3), 0.2, 1.7), (1.4, 11.6, 3.4))
    for s in (-1, 1):
        h.horn("bone", (s * 6.6, -D / 2 - 1.5, -0.05), (s * 9.6, -D / 2 - 2.4, 6.0), (s * 6.4, -D / 2 - 1.9, 11.8), 0.8, n=9, seg=9)
        h.col("tusk", (s * 7.1, -D / 2 - 1.6, 3), (1.5, 1.5, 6))
    h.skull("bone", T(0.7, -D / 2 - 1.0, 15.9), 1.5, horns=1.2)
    h.banner(6.6, -D / 2 - 1.1, 12.2, 2.0, 5.4, False)
    for i, z in enumerate((3.4, 6.2)):                                          # shelf on the back wall
        h.box("furniture", "raw", (0, D / 2 - 0.95, z), (Wd - 2.4, 1.5, 0.24), rot=(0, 0.012 * (1 - 2 * i), 0), jit=0.04)
        for x in (-5.6, 0.2, 5.4):
            h.log("furniture", "log", (x, D / 2 - 0.4, z - 1.2), (x, D / 2 - 1.5, z - 0.1), 0.14, n=6, bow=0, mid=0)
    h.col("shelf", (0, D / 2 - 0.95, 6.2), (Wd - 2.4, 1.5, 0.3))
    for x, z in ((-5.0, 3.5), (-3.2, 3.5), (4.6, 6.3), (-1.0, 6.3)):
        h.lathe("furniture", h.rng.choice(("iron", "rust", "bone")), (x, D / 2 - 1.0, z), [(0, 0.35), (0.4, 0.6), (0.9, 0.5), (1.2, 0.3), (1.35, 0.42)], n=9)
    h.sacks(-6.0, -2.9)
    h.heap(5.9, -4.0, n=5)
    return finish(h, cx, -D / 2 - 1.0, (0.4, 2.9), [(-4.9, 3.0, 0), (5.4, 3.0, 0)])


def chief_hall():
    """Hall of the chief: huge crossed poles under stitched hides, war cloth over the ridge, tusk portal with the skull of a giant beast, throne."""
    h = Orc(303)
    Wd, D, cx = 22.4, 17.6, 0.0
    R = Roof("y", -D / 2, D / 2, -Wd / 2, Wd / 2, 7.4, 8.4, (-0.7, 0.3, 1.0), (28.5, 22.6, 25.4), 1.5, 2.2, 6, 1.5)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda c: R.z(-D / 2, c), -1, 0.72, door, name="wall front")
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda c: R.z(D / 2, c), 1, 0.72, name="wall back")
    h.wall("y", -Wd / 2, -D / 2, D / 2, lambda a: R.z(a, -Wd / 2), -1, 0.66, name="wall left", drop=2.2)
    h.wall("y", Wd / 2, -D / 2, D / 2, lambda a: R.z(a, Wd / 2), 1, 0.66, name="wall right", drop=2.2)
    x0, _ = h.doorway(cx, -D / 2)
    h.double_door(x0, -D / 2 - 1.05)
    h.cover(R, "tile", 0.0, 0.35, rows=8, rag=0.45, step=1.9, col=True)
    for a in (-4.6, 4.2):                                                        # war cloth across the ridge
        h.cover(R, "cloth", 0.75, 0.1, (a - 1.6, a + 1.6), (0.0, 0.62), 8, 0.3, 1.1, part="patches")
    h.ragged(R, [(-1, 0.0, 0.78), (1, -5.5, 0.8), (1, 8.0, 0.7)], (4.0, 0.3))
    h.poles(R, 0.46, (3.0, 5.4), tipbone=(0, 1))
    for s in (-1, 1):                                                            # ribs of a beast hold the hides down
        for y in (-5.7, 0.2, 6.0):
            p = R.at(s, 0.55, y, 0.5)
            h.horn("bone", (s * (Wd / 2 + 2.9), y, -0.05), (s * (Wd / 2 + 2.6), y + 0.4, 10.0), p, 0.62, n=8, seg=8)
            h.col("rib", (s * (Wd / 2 + 2.8), y, 3), (1.2, 1.2, 6))
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    y = -D / 2 - 2.9
    for s in (-1, 1):
        h.horn("bone", (cx + s * 7.0, y, -0.05), (cx + s * 12.4, y - 0.8, 11.5), (cx + s * 2.2, y - 0.3, 21.0), 1.35, n=10, seg=12)
        h.col("tusk", (cx + s * 7.6, y, 4.5), (2.2, 2.2, 9))
        for z, dx in ((1.8, 7.55), (3.4, 8.05)):
            h.lash("bone", (cx + s * dx, y, z), (s * 0.32, 0, 1), 1.18, 0.8)
        h.box("skin", "rock", (cx + s * 7.1, y, 0.4), (3.1, 2.5, 1.1), rot=(0, 0, s * 0.25), jit=0.25)
        h.banner(cx + s * 7.75, -D / 2 - 1.55, 10.9, 2.7, 7.2)
    h.skull("bone", T(cx, -D / 2 - 2.3, 16.6), 2.35, 20, 13, horns=1.5)
    # throne of bone and iron, back wall
    with h.at(T(0, 6.4, FLOOR)):
        h.box("furniture", "rock", (0, 0, 0.35), (5.6, 4.0, 0.7), jit=0.12)
        h.box("furniture", "log", (0, 0.2, 1.75), (3.0, 2.4, 2.1), jit=0.1)
        h.box("furniture", "raw", (0, 1.25, 4.4), (3.2, 0.5, 4.0), rot=(-0.08, 0, 0), jit=0.1)
        h.box("furniture", "hide", (0, 0.0, 2.9), (3.1, 2.3, 0.25), jit=0.1)
        for s in (-1, 1):
            h.horn("furniture", (s * 1.6, 1.2, 1.0), (s * 3.2, 1.2, 5.0), (s * 1.2, 0.9, 8.8), 0.42, n=7)
            h.skull("furniture", T(s * 1.75, -0.7, 3.5), 0.48, 10, 7, tusks=False, jaw=False)
            h.log("furniture", "log", (s * 1.75, 1.2, 2.95), (s * 1.75, -1.0, 2.95), 0.24, n=7, mid=0, end="end")
        h.skull("furniture", T(0, 0.9, 7.2), 0.8, 12, 8, horns=1.0)
        h.col("throne", (0, 0.2, 2.2), (5.6, 3.8, 4.4))
    for s in (-1, 1):
        h.banner(s * 4.6, D / 2 - 0.7, 13.2, 2.6, 7.6)
    h.fire_ring(-3.6, 0.2, FLOOR, 1.8)
    h.table(-7.6, -4.6, FLOOR, 90, 5.0)
    h.fur_bed(-6.9, 6.3, 0)
    h.rack(9.6, -3.2, -90)
    h.heap(8.8, -6.6)
    for s in (-1, 1):
        h.post(s * 5.2, 3.0 if s < 0 else -4.4, R.z(3.0 if s < 0 else -4.4, s * 5.2), 0.6)
    return finish(h, cx, y - 0.5, (7.4, 6.0), [(9.0, 1.9, -90)])


def watchtower():
    """Watchtower on splayed trunks: spiked platform 17 studs up, crooked hide roof, giant skull, war cloth; ladder through a hatch."""
    h = Orc(404)
    ZP, a0, a1, zt = 17.0, 7.2, 5.3, 25.0
    for sx in (-1, 1):
        for sy in (-1, 1):
            b, m, t = V((sx * a0, sy * a0, -0.05)), V((sx * a1, sy * a1, ZP)), V((sx * (a1 + 0.15), sy * a1, zt + (1.4 if sx > 0 else 0)))
            h.path("frames", "log", [b, b.lerp(m, 0.5) + V((h.u(-.25, .25), h.u(-.25, .25), 0)), m, t], [0.95, 0.85, 0.7, 0.55], 9)
            d = m - b
            mat = d.to_track_quat("Z", "Y").to_matrix().to_4x4()
            mat.translation = (b + m) / 2
            h.boxes.append(dict(name="leg", m=mat, size=V((1.5, 1.5, d.length))))
            h.col("roof post", (sx * a1, sy * a1, (ZP + zt) / 2), (1.0, 1.0, zt - ZP))
            h.box("frames", "rock", (sx * a0, sy * a0, 0.35), (2.6, 2.4, 1.0), rot=(0, 0, h.u(-.5, .5)), jit=0.22)
            for z in (8.2, 15.6):
                p = b.lerp(m, z / ZP)
                h.lash("frames", p, d, 0.86, 1.0)
    for ax in ("x", "y"):                                                        # crossed braces; the front stays open below
        for s in (-1, 1):
            for z0, z1 in ((1.2, 8.2), (8.2, 15.6)):
                if ax == "x" and s < 0 and z0 < 5:
                    continue
                q = lambda k, z: (V((k * (a0 + (a1 - a0) * z / ZP), s * (a0 + (a1 - a0) * z / ZP + 0.5), z)) if ax == "x" else V((s * (a0 + (a1 - a0) * z / ZP + 0.5), k * (a0 + (a1 - a0) * z / ZP), z)))  # noqa: E731,B023
                for k in (-1, 1):
                    h.log("frames", "log", q(k * 1.05, z0), q(-k * 1.05, z1), 0.3, 0.25, n=7, bow=0.12, end="end")
            p, e = (V((-7.4, s * 5.6, ZP - 0.95)), V((7.4, s * 5.6, ZP - 0.95))) if ax == "x" else (V((s * 5.6, -7.2, ZP - 0.5)), V((s * 5.6, 7.2, ZP - 0.5)))
            h.log("frames", "log", p, e, 0.45, n=8, end="end")
    # platform with hatch
    e, hx, hy0, hy1 = 6.7, 2.0, 0.9, 5.0
    n = 11
    for i in range(n):
        xa, xb = -e + 2 * e * i / n, -e + 2 * e * (i + 1) / n
        for p, q in (((-e, hy0), (hy1, e)) if xa < hx - 0.01 and xb > -hx + 0.01 else ((-e, e),)):
            h.box("floor", h.rng.choice(("raw", "weathdark", "log")), ((xa + xb) / 2, (p + q) / 2, ZP - 0.15), (xb - xa - 0.05, q - p + h.u(0, 0.5), 0.32), jit=0.03, grain=1)
    hxe = 2.45
    h.col("floor front", (0, (-e + hy0) / 2, ZP - 0.15), (2 * e, e + hy0, 0.3))
    h.col("floor back", (0, (hy1 + e) / 2, ZP - 0.15), (2 * e, e - hy1, 0.3))
    for s in (-1, 1):
        h.col("floor side", (s * (hxe + e) / 2, (hy0 + hy1) / 2, ZP - 0.15), (e - hxe, hy1 - hy0, 0.3))
    # parapet of sharpened stakes, lower at the front
    for s, along in ((-1, "x"), (1, "x"), (-1, "y"), (1, "y")):
        a = -e + 0.5
        while a < e - 0.2:
            r = h.u(0.38, 0.56)
            z1 = ZP + (h.u(3.6, 4.4) if along == "x" and s < 0 else h.u(4.2, 6.2))
            x, y = (a, s * e) if along == "x" else (s * e, a)
            h.stake("spikes", x, y, ZP - 1.3 - h.u(0, 0.8), z1, r, lean=(0, s * 0.45) if along == "x" else (s * 0.45, 0), n=6)
            a += r * 1.9
        for z in (ZP + 0.6, ZP + 2.6):
            p, q = (V((-e - 0.6, s * (e - 0.35), z)), V((e + 0.6, s * (e - 0.35), z + h.u(-.2, .2)))) if along == "x" else (V((s * (e - 0.35), -e - 0.6, z)), V((s * (e - 0.35), e + 0.6, z)))
            h.log("frames", "log", p, q, 0.24, n=7, mid=0, end="end")
        h.col("parapet", (0, s * (e + 0.15), ZP + 2) if along == "x" else (s * (e + 0.15), 0, ZP + 2), (2 * e, 0.9, 4) if along == "x" else (0.9, 2 * e, 4))
    R = Roof("y", -5.4, 5.4, -5.5, 5.5, 25.6, 27.2, (0.6, -0.5, 0.4), (35.5, 32.2, 34.5), 1.7, 1.5, 4, 1.0)
    h.cover(R, "tile", 0.0, 0.3, rows=6, rag=0.5, step=1.7, col=True)
    h.poles(R, 0.33, (1.8, 3.8), tail=1.2, tipbone=(0,))
    h.ragged(R, [(-1, 2.0, 0.62)], (3.6, 0.45), "cloth")
    for s in (-1, 1):
        h.log("frames", "log", (-5.9, s * 5.3, 24.5), (5.9, s * 5.3, 25.9), 0.34, n=7, end="end")
    # hide wind screen at the back, skull and cloth at the front
    h.skull("bone", T(0, -e - 0.75, ZP + 1.8), 1.7, horns=1.4)
    h.banner(0, -e - 0.6, ZP - 1.4, 4.2, 7.0)
    for s in (-1, 1):
        h.horn("bone", (s * 6.3, -6.2, ZP - 0.3), (s * 8.6, -8.4, ZP + 1.5), (s * 7.4, -8.3, ZP + 6.2), 0.55)
        h.trophy(s * 7.3, 7.3, ZP - 1, 8.2, 0.55)
    # ladder: climbed from its -y side
    for s in (-1, 1):
        h.log("ladder", "log", (s * 1.25, 4.5, 0), (s * 1.2, 4.5, ZP + 3.4), 0.2, n=7, end="end")
    for i in range(19):
        z = 0.9 + i * 1.02
        h.log("ladder", "raw", (-1.6, 4.35, z + h.u(-.06, .06)), (1.6, 4.35, z + h.u(-.06, .06)), 0.13, n=6, bow=0, mid=0)
    h.ladders.append((V((0, 4.5, (ZP + 3.0) / 2)), V((2.0, 1.0, ZP + 3.0))))
    h.barrel(-5.0, -4.8, ZP, 3.0, 0.95, "raw")
    h.door, h.chest = V((0, -9.6, 0)), V((4.7, 3.4, ZP))
    return h


def palisade_gate():
    """Palisade gate: giant trunks, spiked double gate, lintel with skulls, tusks and war cloth, palisade wings to both sides."""
    h = Orc(505)
    gw = GATE_W / 2
    for s in (-1, 1):
        for x, y, z, r in ((gw + 1.45, 0.2, 21.5, 1.3), (gw + 2.0, 3.3, 18.6, 1.0), (gw + 4.0, 1.4, 17.2, 1.0)):
            z += h.u(-1, 1)
            h.stake("frames", s * x, y, -0.05, z, r, lean=(s * 0.2 if x > gw + 1.5 else 0.0, 0), n=10, tip=1.8)
            h.col("trunk", (s * x, y, z / 2), (r * 1.8, r * 1.8, z))
            for zz in (3.6, 9.4, 13.2):
                h.lash("frames", (s * x, y, zz), (0, 0, 1), r * 1.0, 0.8, "rope" if zz != 9.4 else "iron")
        # palisade wing
        a = gw + 4.9
        while a < 16.2:
            r = h.u(0.62, 0.88)
            h.stake("spikes", s * a, 1.6 + h.u(-.15, .15), -0.05, h.u(11.2, 14.2), r, lean=(h.u(-.3, .3), h.u(-.3, .1)), n=7)
            a += r * 1.75
        for z in (3.2, 8.8):
            h.log("frames", "log", (s * (gw + 3.6), 2.55, z), (s * 16.6, 2.55, z + h.u(-.4, .4)), 0.42, n=7, end="end")
        h.col("palisade", (s * 14.1, 1.7, 6.2), (5.6, 1.9, 12.4))
        h.abatis([(s * x, 0.5, 0, -1) for x in (11.6, 13.0, 14.4, 15.8)], 5.2, 0.34, 0.5)
        h.col("spikes", (s * 13.7, -0.5, 1.8), (5.2, 2.2, 3.6))
        h.horn("bone", (s * (gw + 1.5), 0.3, 13.4), (s * (gw + 5.4), -3.2, 15.4), (s * (gw + 3.4), -3.2, 23.0), 0.95, n=9, seg=9)
        h.banner(s * (gw + 2.75), -1.45, 12.6, 3.0, 8.0)
        h.skull("bone", T(s * (gw + 1.45), -1.35, 3.6 + 13.2, 0), 0.75, 12, 8, horns=0.8)
    h.log("frames", "log", (-gw - 4.6, -0.5, 15.1), (gw + 4.8, -0.5, 15.5), 0.85, 0.75, n=10, end="end")
    h.log("frames", "log", (-gw - 4.0, 0.9, 18.4), (gw + 4.2, 0.9, 17.9), 0.65, 0.7, n=9, end="end")
    h.log("frames", "log", (-gw - 3.4, 3.0, 15.4), (gw + 3.2, 3.0, 15.3), 0.6, n=8, end="end")
    h.col("lintel", (0, 0, 16.7), (2 * gw + 8, 3.0, 4.6))
    for i in range(9):
        x = -6.0 + 12.0 * i / 8
        h.stake("spikes", x, 0.2, 14.9, h.u(19.6, 22.2), h.u(0.32, 0.46), lean=(h.u(-.4, .4), 0), n=6)
    h.cover_strip(-5.6, 5.6, 17.0, 14.4, -1.3)
    h.skull("bone", T(0, -1.35, 17.4), 2.1, 20, 13, horns=1.6)
    for x in (-4.6, 4.6):
        h.skull("bone", T(x, -1.5, 16.6), 0.7, 10, 7, horns=0.0)
    y = -1.05
    h._open("door", "Gate", [dict(asset="gate-leaf-l", at=V((-gw + 0.1, y, 0.12)), axis="up", sign=-1), dict(asset="gate-leaf-r", at=V((gw - 0.1, y, 0.12)), axis="up", sign=1)],
            (0, y, 0.12 + GATE_LEAF_H / 2), (GATE_W, 0.9, GATE_LEAF_H), 100, 1.0)
    h.door, h.chest = V((0, -9.0, 0)), V((0, 9.0, 0))
    return h


def cover_strip(h, x0, x1, z1, z0, y):
    """Fringe of torn hide under a beam."""
    n = 12
    for i in range(n):
        a, b = x0 + (x1 - x0) * i / n, x0 + (x1 - x0) * (i + 1) / n
        lo, dy = z0 - h.u(-0.2, 0.9), h.u(-.08, .08)
        for sg in (-1, 1):
            h.poly("cloth", "cloth" if i % 3 else "hide", [(a - .05, y + dy + sg * .04, z1), (b + .05, y + dy + sg * .04, z1), (b - 0.1, y + dy + sg * .04, lo + h.u(0, .5)), (a + 0.2, y + dy + sg * .04, lo)], (0, sg, 0))


Orc.cover_strip = cover_strip


def hut_ribs():
    """Carcass hut: hides stretched over the ribs of a dead beast, spine along the ridge, its skull over the door."""
    h = Orc(606)
    Wd, D, cx = 16.4, 12.0, 0.0
    R = Roof("y", -D / 2, D / 2, -Wd / 2, Wd / 2, 2.6, 2.6, (-0.4, 0.2, 0.6), (18.8, 16.4, 15.4), 0.25, 1.3, 5, 0.55, arch=2.7)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda c: R.z(-D / 2, c), -1, 0.55, door, name="wall front")
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda c: R.z(D / 2, c), 1, 0.55, name="wall back")
    for s, nm in ((-1, "wall left"), (1, "wall right")):
        h.wall("y", s * Wd / 2, -D / 2, D / 2, lambda a, s=s: R.z(a, s * Wd / 2), s, 0.5, name=nm, drop=0.2)
    x0, _ = h.doorway(cx, -D / 2, 1.5)
    h.double_door(x0, -D / 2 - 1.05)
    h.cover(R, "tile", 0.0, 0.3, rows=10, rag=0.3, step=1.5, col=True)
    h.ribs(R, 0.55)
    h.spine(R, 9, 0.62)
    h.ragged(R, [(1, -1.0, 0.72)], (3.4, 0.3), "cloth")
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    h.skull("bone", T(cx, -D / 2 - 1.6, 16.2), 1.9, 18, 12, horns=1.2)
    h.trophy(8.4, -D / 2 - 1.8, 0, 5.8, 0.5, (0.2, 0))
    h.banner(-7.0, -D / 2 - 1.75, 7.6, 1.7, 4.4, False)
    h.fur_bed(-4.3, 4.0)
    h.fire_ring(-4.4, -0.8, FLOOR, 1.3)
    h.heap(5.6, -3.6, n=4)
    h.stretched(3.2, D / 2 - 0.4, 7.0, 4.6, 4.2)
    h.skull("bone", T(-2.6, D / 2 - 0.6, 7.6), 0.8, 12, 8, horns=1.0)
    h.box("furniture", "raw", (-3.0, D / 2 - 0.9, 4.2), (5.4, 1.1, 0.22), rot=(0, 0.02, 0), jit=0.04)
    for x in (-4.6, -3.2, -1.4):
        h.lathe("furniture", h.rng.choice(("iron", "bone")), (x, D / 2 - 0.95, 4.3), [(0, 0.3), (0.35, 0.5), (0.8, 0.42), (1.05, 0.25), (1.2, 0.36)], n=8)
    return finish(h, cx, -D / 2 - 1.6, (3.6, 3.6), [(6.0, 0.4, -90)])


def hut_steep():
    """Leaning hide hut: tall crooked pole frame, stitched hides down to the low walls, bundled poles like horns against the sky."""
    h = Orc(707)
    Wd, D, cx = 15.6, 12.0, -0.6
    R = Roof("y", -D / 2, D / 2, -Wd / 2, Wd / 2, 9.4, 8.2, (0.4, 1.8, 2.8), (24.6, 20.4, 21.8), 1.5, 1.7, 5, 1.0)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda c: R.z(-D / 2, c), -1, 0.58, door, name="wall front")
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda c: R.z(D / 2, c), 1, 0.58, name="wall back")
    for s, nm in ((-1, "wall left"), (1, "wall right")):
        h.wall("y", s * Wd / 2, -D / 2, D / 2, lambda a, s=s: R.z(a, s * Wd / 2), s, 0.58, name=nm, drop=2.2)
    x0, _ = h.doorway(cx, -D / 2)
    h.door_leaf("door-hide", x0, -D / 2 - 1.05, FLOOR + 0.05)
    h.cover(R, "tile", 0.0, 0.32, rows=7, rag=0.5, step=1.7, col=True)
    h.ragged(R, [(-1, -1.5, 0.75), (1, 2.5, 0.5)], (3.8, 0.35))
    h.cover(R, "cloth", 0.75, 0.1, (-6.2, -4.0), (0.0, 0.7), 6, 0.3, 1.1, part="patches")
    h.poles(R, 0.38, (2.8, 5.2), tipbone=(0,))
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    h.skull("bone", T(0.2, -D / 2 - 1.75, 16.4), 1.3, horns=1.3)
    for s, x in ((-1, -7.9), (1, 7.3)):
        h.horn("bone", (x, -D / 2 - 1.7, -0.05), (x + s * 2.6, -D / 2 - 2.2, 4.5), (x + s * 0.4, -D / 2 - 2.6, 8.6), 0.62)
        h.col("tusk", (x + s * 0.6, -D / 2 - 1.8, 2), (1.2, 1.2, 4))
    h.fur_bed(-3.9, 4.0)
    h.fire_ring(4.6, -3.5, FLOOR, 1.3)
    h.stool(-5.6, -0.4, FLOOR)
    h.stretched(3.0, D / 2 - 0.4, 7.4, 5.0, 4.6)
    h.skull("bone", T(-3.6, D / 2 - 0.6, 8.6), 0.8, 12, 8, horns=1.0)
    return finish(h, cx, -D / 2 - 1.6, (3.0, 3.6), [(5.9, 1.0, -90)])


def hut_scrap():
    """Scrap hut: lean-to of wreck timber and rusty plates with a steep single slope, barred window, skull totem."""
    h = Orc(808)
    Wd, D, cx = 17.0, 12.2, -2.6
    R = Roof("x", -Wd / 2, Wd / 2, -D / 2, D / 2, 15.4, 7.8, (-4.3, -4.9, -4.5), (16.8, 17.4, 19.4), 1.4, 1.4, 5, 0.3)
    door = [(cx - DOOR_W / 2, cx + DOOR_W / 2, 0, DOOR_TOP)]
    h.wall("x", -D / 2, -Wd / 2, Wd / 2, lambda a: R.z(a, -D / 2), -1, holes=door, windows=[(4.6, 7.4, 5.4, 8.0)], style="planks", name="wall front")
    h.wall("x", D / 2, -Wd / 2, Wd / 2, lambda a: R.z(a, D / 2), 1, 0.6, name="wall back", drop=1.5)
    for s, nm in ((-1, "wall left"), (1, "wall right")):
        h.wall("y", s * Wd / 2, -D / 2, D / 2, lambda c, s=s: R.z(s * Wd / 2, c), s, 0.6, name=nm)
    for s in (-1, 1):
        h.stake("frames", s * (Wd / 2 + 0.2), -D / 2 - 0.3, 0, 20.5 if s > 0 else 18.4, 0.7, lean=(s * 0.5, -0.2), n=8)
    x0, _ = h.doorway(cx, -D / 2)
    h.door_leaf("door-iron", x0, -D / 2 - 1.05, FLOOR + 0.05)
    h.cover(R, "barktile", 0.0, 0.25, rows=4, rag=0.12, step=2.6, col=True)
    h.slabs(R, 5, ("rust", "weathdark", "log", "iron", "weathdark"), (1.8, 3.4))
    h.poles(R, 0.34, (1.8, 4.0), tipbone=(0, 5))
    h.ragged(R, [(1, -3.0, 0.45), (1, 4.6, 0.7)], (4.2, 0.35))
    h.ground_floor(Wd - 0.4, D - 0.4, "earth")
    for x, z, w, t, r in ((6.3, 2.7, 2.8, 2.4, -0.12), (-8.0, 7.6, 1.5, 3.4, 0.05)):
        h.patch_iron(x, -D / 2 - 0.62, z, w, t, rot=r)
    for s in (-1, 1):
        h.horn("bone", (cx + s * 6.3, -D / 2 - 1.9, -0.05), (cx + s * 8.6, -D / 2 - 2.4, 6.5), (cx + s * 3.2, -D / 2 - 2.0, 14.0), 0.72, n=9, seg=9)
        h.col("tusk", (cx + s * 6.7, -D / 2 - 1.9, 3), (1.4, 1.4, 6))
    h.skull("bone", T(cx, -D / 2 - 1.5, 14.4), 1.4, horns=1.3)
    h.trophy(9.2, -D / 2 - 2.0, 0, 9.4, 0.7, (0.4, 0), 0.9)
    h.trophy(8.1, -D / 2 - 2.3, 0, 6.0, 0.5, (-0.3, 0), 0.0)
    h.banner(6.2, -D / 2 - 2.0, 13.6, 2.6, 5.0)
    h.abatis([(-Wd / 2 - 0.9, y, -1, 0) for y in (-3.6, -2.0, -0.4, 1.2, 2.8)], 3.4, tilt=0.3)
    h.fur_bed(5.0, 4.0)
    h.fire_ring(5.2, -2.8, FLOOR, 1.3)
    h.sacks(-7.0, -2.4)
    h.stretched(-1.6, D / 2 - 0.4, 5.2, 4.4, 3.4)
    return finish(h, cx, -D / 2 - 1.4, (-1.6, 3.8), [(-6.2, 3.7, 0)])


# ================================================================ leaves
def leaf(w, ht, side, surf="log", n=4, bands=(1.7, 5.7, 9.6), kind="spikes"):
    """Crude leaf from uneven boards, runs to side * w from the hinge; outside = -y."""
    def fn():
        h = Orc(round(w * 10) + side + len(kind))
        b = w / n
        for i in range(n):
            lo, hi = h.u(0.0, 0.25), ht - h.u(0.0, 0.7)
            h.box("leaf", h.rng.choice((surf, surf, "weathdark", "raw")), (side * b * (i + 0.5), h.u(-.03, .03), (lo + hi) / 2), (b - 0.02, 0.5, hi - lo), rot=(0, h.u(-.004, .004), 0), jit=0.025, grain=2)
        h.box("leaf", "barktile", (side * w / 2, 0.02, ht / 2), (w - 0.3, 0.2, ht - 1.0))    # dark backing: no light through the joints
        for z in bands:
            tilt = h.u(-0.05, 0.05)
            h.box("leaf", "raw", (side * w / 2, 0.36, z), (w - 0.3, 0.26, 0.9), rot=(0, tilt, 0), jit=0.05)
            h.box("leaf", "rust" if kind != "hide" else "raw", (side * (w / 2 - 0.05), -0.33, z), (w - 0.25, 0.14, 0.75), rot=(0, tilt, 0), jit=0.04)
            k = max(2, round(w / 1.5))
            for i in range(k):
                x = side * (0.6 + (w - 1.2) * i / (k - 1))
                h.spike("leaf", "iron" if kind != "hide" else "bone", (x, -0.36, z), (x, -0.95 if kind == "spikes" else -0.62, z), 0.2, 6)
            h.log("leaf", "iron", (side * 0.08, -0.4, z - 0.45), (side * 0.08, -0.4, z + 0.45), 0.15, n=7, bow=0, end="iron", mid=0)
        if kind == "hide":                                                       # stitched hide nailed over the boards
            q = lambda u, v: V((side * w * u, -0.32, ht * v))  # noqa: E731
            h.poly("leaf", "tile", [q(0.1, 0.2), q(0.93, 0.17), q(0.9, 0.84), q(0.07, 0.8)], (0, -1, 0))
        if kind == "iron":
            for z in ((bands[0] + bands[1]) / 2, (bands[1] + bands[2]) / 2):
                x = side * w * h.u(0.35, 0.65)
                h.box("leaf", "rust", (x, -0.31, z), (w * 0.45, 0.14, 2.3), rot=(0, h.u(-.12, .12), 0), jit=0.1)
        x = side * (w - 0.75)
        for s in (-1, 1):                                                        # bone handle on both sides
            h.path("leaf", "bone", [(x, s * 0.3, 3.7), (x, s * 0.72, 4.1), (x, s * 0.72, 5.0), (x, s * 0.3, 5.4)], [0.13, 0.12, 0.12, 0.13], 6)
        h.col("leaf", (side * w / 2, 0, ht / 2), (w, 0.7, ht))
        return h
    return fn


HOUSES = {"long-hut": (long_hut, "Orc long hut"), "loot-hut": (loot_hut, "Orc loot hut"), "chief-hall": (chief_hall, "Hall of the orc chief"),
          "watchtower": (watchtower, "Orc watchtower"), "palisade-gate": (palisade_gate, "Orc palisade gate"),
          "hut-ribs": (hut_ribs, "Orc rib hut"), "hut-steep": (hut_steep, "Orc hide hut"), "hut-scrap": (hut_scrap, "Orc scrap hut")}
PARTS = {
    "door-l": (leaf(4.42, LEAF_H, 1, n=3), "Left leaf of the spiked double door, 4.42 x 11.25, runs to +x from the hinge", W.HINGE),
    "door-r": (leaf(4.42, LEAF_H, -1, n=3), "Right leaf of the spiked double door, 4.42 x 11.25, runs to -x from the hinge", W.HINGE),
    "door-iron": (leaf(8.86, LEAF_H, 1, n=6, kind="iron"), "Plank door with rusty plates, 8.86 x 11.25, runs to +x from the hinge", W.HINGE),
    "door-hide": (leaf(8.86, LEAF_H, 1, n=6, kind="hide"), "Plank door covered with stitched hide, 8.86 x 11.25, runs to +x from the hinge", W.HINGE),
    "gate-leaf-l": (leaf(6.36, GATE_LEAF_H, 1, n=5, bands=(2.0, 6.8, 11.4)), "Left palisade gate leaf 6.36 x 13.4, runs to +x from the hinge", W.HINGE),
    "gate-leaf-r": (leaf(6.36, GATE_LEAF_H, -1, n=5, bands=(2.0, 6.8, 11.4)), "Right palisade gate leaf 6.36 x 13.4, runs to -x from the hinge", W.HINGE),
}


def make(key):
    if key in PARTS:
        return PARTS[key][0]()
    h = HOUSES[key][0]()
    for p in h.parts.values():                                                   # slanted feet of tusks and trunks end just below the ground
        p.co = [V((q.x, q.y, max(q.z, -0.2))) for q in p.co]
    lo, hi = h.bounds()
    h.shift((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, 0))
    return h


# ================================================================ checks
def inside(b, p, grow):
    q = b["m"].inverted() @ p
    return all(abs(q[i]) < b["size"][i] / 2 + grow[i] for i in range(3))


_check_walls = W.check_walls


def check_walls(key, h, bvh):
    """The wood kit ray check; a miss is confirmed 0.005 studs to all sides, because a ray exactly on a shared triangle edge can slip through."""
    n, gaps = _check_walls(key, h, bvh)
    real = []
    for g_ in gaps:
        _k, along, line, a, z, side = g_
        sg = 1 if side.endswith("+") else -1
        for da, dz in ((-0.005, -0.005), (0.005, -0.005), (-0.005, 0.005), (0.005, 0.005)):
            o = V((a + da, line + sg * 0.6, z + dz)) if along == "x" else V((line + sg * 0.6, a + da, z + dz))
            d = V((0, -sg, 0)) if along == "x" else V((-sg, 0, 0))
            if bvh.ray_cast(o, d, 1.2)[0] is None:
                real.append(g_)
                break
    return n, real


W.check_walls = check_walls


def check(key, h, models):
    lo, hi = h.bounds()
    size, W.SLOT = hi - lo, PLOT[key]
    if key == "watchtower":
        assert size.x <= W.SLOT[0] and size.y <= W.SLOT[1] and lo.z > -0.25, (key, tuple(size), lo.z)
        (at, s), = h.ladders
        for k in range(40):                                                      # climbing body 2 x 1.4 on the -y side, then a step to the front
            z = 2.8 + (s.z - 1.0) * k / 39
            for b in h.boxes:
                assert not inside(b, V((at.x, at.y - 1.6, z)), (1.0, 0.8, 0.0)), (key, "ladder blocked by", b["name"], z)
        for p in (V((0, 0, 0)), V((0, -3.5, 0)), V((4.0, -2, 0))):
            for b in h.boxes:
                assert not inside(b, p + V((0, 0, h.chest.z + 2.9)), (1.0, 1.0, 2.6)), (key, "platform blocked by", b["name"])
        for b in h.boxes:
            assert not inside(b, h.chest + V((0, 0, 1.3)), (1.2, 1.0, 1.1)), (key, "chest spot blocked by", b["name"])
        return [f"{key}: bounds {size.x:.1f} x {size.y:.1f} x {size.z:.1f}, {len(h.boxes)} boxes, ladder, platform and chest spot clear"]
    out = W.check_house(key, h, models)
    for p, yaw in h.spots:
        for b in h.boxes:
            assert not inside(b, p + V((0, 0, 1.3)), (1.2, 1.2, 1.1)), (key, "container spot blocked by", b["name"], tuple(p))
        out.append(f"{key}: container spot {tuple(round(x, 1) for x in p)} yaw {yaw} free")
    return out


# ================================================================ output
def build(key, h):
    house = key in HOUSES
    desc, pivot = (HOUSES[key][0].__doc__.strip(), W.CENTRED) if house else PARTS[key][1:]
    asset, chunks = PREFIX + key, h.chunks()
    b = L.Build(asset, "Orchouse " + key.replace("-", " ").title(), 3000 * len(chunks), xy_tol=200.0,
                props={"eldoria_world": "ashlands", "eldoria_solid": False, "eldoria_ground_embed": 100.0, "eldoria_kit": "orc house kit", "eldoria_waive": "" if house else "min Z"})
    h.emit(b)
    for i, x in enumerate(h.boxes):
        s = x["size"] / 2
        b.col_hull(f"{i + 1:02d} {x['name']}", [(x["m"] @ V((sx * s.x, sy * s.y, sz * s.z))) * IM.STUD for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)], "whole model")
    for m in b.modules:
        if house and m["name"].split()[0] in ("furniture", "hearth", "cloth", "patches"):
            m["role"] = "detail"
    L.finalize(b, dict(description=desc.rstrip(".") + ".", generator=GEN, pivot=pivot, max_triangles=3000,
                       notes="Studs. Placement, hinges, colliders and collision boxes: tools/studio/vr_orchouse_data.luau (generated). Visual meshes CanCollide = false."),
               previews=False, replace=True, trim=False)
    sp = IM.REPO / "assets/specs" / f"{asset}.json"
    spec = json.loads(sp.read_text(encoding="utf-8"))
    for m in spec["modules"]:
        m.pop("cell_origin_m"), m.pop("cell_modules")
    spec["maxTriangles"], spec["maxTrianglesPerMesh"] = 3000 * len(chunks), 3000
    spec["budgetBasis"] = f"3000 per mesh x {len(chunks)} meshes (as the wood house kit; one material per mesh)"
    spec["textures"] = {
        "convention": "docs/TRIM-SHEET-CONVENTION.md", "sheets": ["Blacktusk | trim sheet"],
        "files": [f"assets/textures/blacktusk/blacktusk-trim-{c}.png" for c in ("albedo", "normal", "roughness")],
        "note": "sheet already uploaded (assets/studio/trim-sheet-ids.json); nothing new generated",
        "vertexColour": "Col: grey ambient occlusion only; not verified in Studio together with a SurfaceAppearance", "studioStatus": "GLB not imported or uploaded"}
    spec["collision"]["note"] = "boxes (tilted ones for the roofs); visual meshes CanCollide = false; the leaves have an own Collider part, see docs/OPENABLES.md"
    sp.write_text(json.dumps(spec, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    tags = {"orchouse", "kit", "wood", "hide", "bone"} | ({"house", "enterable"} if house and key not in ("watchtower", "palisade-gate") else {"fortification"} if house else {"door", "openable"})
    (IM.REPO / "assets/catalog/models" / f"{asset}.json").write_text(json.dumps({
        "id": asset, "summary": spec["description"], "category": "structure" if house else "prop", "realms": ["orc"], "tags": sorted(tags), "ids": [],
        "notes": f"Pivot: {pivot}. Placement data: tools/studio/vr_orchouse_data.luau. Built only: not imported, uploaded or placed."}, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print("BUILT", asset, spec["dimensions"], ", ".join(f"{m['name']}={m['triangles']}" for m in spec["modules"]))


def write_data(models):
    lua, g, row = W.lua, W.g, W.box_row
    o = ["-- Generated by tools/gen/orc_house_kit.py. Do not edit by hand.",
         "-- Same format and frame as vr_woodhouse_data.luau (x right, y up, front = +Z, studs, ground y = 0, pivot = middle of the plot).",
         "-- plot: largest footprint allowed for the module (tools/design/settlement_plans.py); footprint: real bounds with closed leaves.",
         "-- Extra fields: kind (house | tower | gate); lootSpots = further floor places for containers (yaw in degrees about +Y, 0 = front to +Z);",
         "-- ladders = climbable volumes (TrussPart; climbed from the +Z side). A gate has insidePoint instead of chestSpot.",
         "-- stylua: ignore", "return {", "\tversion = 1,", f"\tdoorway = {{ width = {lua(DOOR_W)}, height = {lua(DOOR_TOP - FLOOR)} }},", "\thouses = {"]
    for key, (_fn, label) in HOUSES.items():
        h = models[key]
        lo, hi = h.bounds()
        kind = {"watchtower": "tower", "palisade-gate": "gate"}.get(key, "house")
        o += [f'\t\t["{key}"] = {{', f"\t\t\tasset = {lua(PREFIX + key)},", f"\t\t\tlabel = {lua(label)},", f"\t\t\tkind = {lua(kind)},", f"\t\t\tplot = {lua(PLOT[key])},",
              f"\t\t\tfootprint = {lua((hi.x - lo.x, hi.y - lo.y))},", f"\t\t\theight = {lua(hi.z)},", f"\t\t\tdoorPoint = {lua(g(h.door))},",
              f"\t\t\t{'insidePoint' if kind == 'gate' else 'chestSpot'} = {lua(g(h.chest))},",
              "\t\t\tlootSpots = { " + ", ".join(lua(dict(position=g(p), yaw=yaw)) for p, yaw in h.spots) + " }," if h.spots else "\t\t\tlootSpots = {},"]
        o.append("\t\t\tladders = { " + ", ".join(lua(dict(position=g(p), size=(s.x, s.z, s.y))) for p, s in h.ladders) + " }," if h.ladders else "\t\t\tladders = {},")
        o.append("\t\t\topenables = {" if h.openables else "\t\t\topenables = {},")
        for p in h.openables:
            c = row(p["collider"])
            o += ["\t\t\t\t{", f"\t\t\t\t\tid = {lua(p['id'])}, label = {lua(p['label'])}, openAngle = {lua(p['angle'])}, openSeconds = {lua(p['seconds'])},",
                  f"\t\t\t\t\tcollider = {lua(dict(position=c['position'], size=c['size']))},", "\t\t\t\t\tleaves = {"]
            for i, f in enumerate(p["leaves"], 1):
                o.append("\t\t\t\t\t\t" + lua(dict(name=f"Leaf{i}", asset=PREFIX + f["asset"], position=g(f["at"]), yaw=0.0, hingeX=g((1, 0, 0)), hingeY=g((0, 0, 1)), hingeSign=f["sign"])) + ",")
            o += ["\t\t\t\t\t},", "\t\t\t\t},"]
        o += (["\t\t\t},"] if h.openables else []) + ["\t\t\tboxes = {"] + [f"\t\t\t\t{lua(row(b))}," for b in h.boxes] + ["\t\t\t},", "\t\t},"]
    o += ["\t},", "}", ""]
    DATA.write_text("\n".join(o), encoding="ascii", newline="\n")
    print("DATA", DATA.name)


# ================================================================ previews (from the saved .blend files)
def stage(draft, res=(1200, 860)):
    s = W.stage(draft)
    s.render.resolution_x, s.render.resolution_y = res
    s.objects["ground"].data.materials.clear()
    s.objects["ground"].data.materials.append(L.C.material("ash ground", "#6E6355", 0.98))
    return s


def figure(s, at):
    """Scale figure of exactly 5.5 studs (the helper is 5.0 high)."""
    o = IM.figure(s, at, (0.75, 0.85, 0.95))
    o.matrix_world = Matrix.Translation(V(at)) @ Matrix.Scale(1.1, 4)


def mosaic(paths, out, cols):
    """Join equally sized renders into one sheet."""
    import numpy as np
    ims = []
    for p in paths:
        im = bpy.data.images.load(str(p))
        w, ht = im.size
        a = np.empty(w * ht * 4, np.float32)
        im.pixels.foreach_get(a)
        ims.append(a.reshape(ht, w, 4))
    rows = [np.concatenate(ims[i:i + cols], 1) for i in range(0, len(ims), cols)]
    a = np.concatenate(rows[::-1], 0)
    im = bpy.data.images.new("sheet", a.shape[1], a.shape[0])
    im.pixels.foreach_set(a.ravel())
    im.filepath_raw, im.file_format = str(out), "PNG"
    out.parent.mkdir(parents=True, exist_ok=True)
    im.save()
    print("SHEET", out)


def views(keys, models, draft):
    tmp = Path(tempfile.mkdtemp(prefix="orcviews"))
    for key in keys:
        h = models[key]
        lo, hi = h.bounds()
        c, r, one = V((0, 0, hi.z * 0.46)), (hi - lo).length, Matrix.Identity(4)
        shots = []

        def shoot(s, nm, eye, tgt, lens=36):
            shots.append(tmp / f"{key}-{nm}.png")  # noqa: B023
            IM.shoot(s, shots[-1], eye, tgt, lens)
        s = stage(draft)
        W.put_house(s, key, h, one, ())
        figure(s, h.door + V((6.5 if key != "watchtower" else 4.0, 0.0, 0)))
        shoot(s, "front", c + V((0.12, -1, 0.05)).normalized() * r * 1.38, c)
        shoot(s, "three-quarter", c + V((0.8, -1, 0.35)).normalized() * r * 1.38, c)
        s.objects["sun"].rotation_euler = (-V((-0.45, 0.85, 0.6))).to_track_quat("-Z", "Y").to_euler()
        shoot(s, "rear", c + V((-0.7, 1, 0.3)).normalized() * r * 1.38, c)
        s = stage(draft)
        W.put_house(s, key, h, one, True)
        figure(s, h.door + V((0, 4.5 if key != "watchtower" else 6.0, FLOOR if key not in ("watchtower", "palisade-gate") else 0)))
        shoot(s, "open", c * 0.75 + V((-0.35, -1, 0.1)).normalized() * r * 1.0, c * 0.75)
        s = stage(draft)                                                          # from above, roof taken off
        W.put_house(s, key, h, one, True, ("roof", "rafters", "patches") if key != "palisade-gate" else ())
        figure(s, V((h.door.x, h.door.y + (9.0 if key != "watchtower" else 7.0), FLOOR if key not in ("watchtower", "palisade-gate") else 17 if key == "watchtower" else 0)))
        k = max(PLOT[key])
        if key == "watchtower":
            shoot(s, "inside", V((10, -20, 42)), V((0, 0, 17)), 36)
        else:
            shoot(s, "inside", V((1, -k * 0.5 - 6, k * 0.95 + 22)), V((0, 0.5, 3)), 34)
        s = stage(draft)                                                          # eye level
        W.put_house(s, key, h, one, True)
        lamp = bpy.data.objects.new("lamp", bpy.data.lights.new("lamp", "POINT"))
        lamp.data.energy, lamp.data.color, lamp.data.shadow_soft_size = 9000, (1.0, 0.72, 0.45), 1.0
        lamp.location = (0, 0, 9) if key != "watchtower" else (0, 0, 24)
        s.collection.objects.link(lamp)
        if key == "watchtower":
            shoot(s, "eye", V((1, -13, 5.5)), V((0, 3, 13)), 20)
        elif key == "palisade-gate":
            shoot(s, "eye", V((4, 24, 7)), V((0, 0, 9)), 26)
        else:
            shoot(s, "eye", V((h.door.x + 2.4, h.openables[0]["collider"]["m"].translation.y + 0.6, 6.6)), V((h.chest.x * 0.3 - 0.8, 7, 5.2)), 15)
        mosaic(shots, PREVIEWS / f"{key}.png", 3)
    if not draft or len(keys) == len(HOUSES):
        s = stage(draft, (2600, 760))
        x = -121.0
        for i, key in enumerate(("hut-steep", "loot-hut", "long-hut", "chief-hall", "palisade-gate", "watchtower", "hut-ribs", "hut-scrap")):
            x += PLOT[key][0] / 2
            W.put_house(s, key, models[key], T(x, 0, 0), i % 2 == 1)
            figure(s, V((x + 6.8, -14, 0)))
            x += PLOT[key][0] / 2 + 4
        IM.shoot(s, PREVIEWS / "lineup.png", V((0, -235, 30)), V((0, 0, 15)), 32)
        s = stage(draft, (1800, 900))
        x = -24.0
        for key, w in (("door-l", 5), ("door-r", 7), ("door-iron", 11), ("door-hide", 11), ("gate-leaf-l", 8), ("gate-leaf-r", 7)):
            W.place(key, T(x + (4.5 if key == "door-r" else 6.4 if key == "gate-leaf-r" else 0), 0, 0.05), s)
            x += w
        figure(s, V((x - 1, -1, 0)))
        IM.shoot(s, PREVIEWS / "leaves.png", V((-2, -50, 7)), V((-1, 0, 6)), 34)


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []

    def names(flag):
        i = argv.index(flag) + 1
        return argv[i].split(",") if i < len(argv) and not argv[i].startswith("--") else None
    only = names("--only") if "--only" in argv else None
    models = {k: make(k) for k in (*HOUSES, *PARTS)}
    for kk, hh in models.items():
        assert all(sum(len(f[0]) - 2 for f in c[2]) <= 3000 for c in hh.chunks()), kk
        assert {p.sheet for p in hh.parts.values()} == {"bt"}, (kk, "uses a second sheet")
        if "--check" in argv:
            b0, b1 = hh.bounds()
            print("SIZE", kk, [round(v, 1) for v in b1 - b0], len(hh.chunks()), "meshes", hh.tris(), "tris")
    wound = [w for kk, hh in models.items() for w in W.check_winding(kk, hh)]
    print(f"WINDING {'FAIL' if wound else 'OK'}: {len(wound)} inside-out boxes in {len(models)} models", *wound[:6])
    assert not wound
    failed = []
    for kk in HOUSES:
        if not only or kk in only:
            try:
                for line in check(kk, models[kk], models):
                    print("CHECK OK", line)
            except AssertionError as err:
                failed.append(kk)
                print("CHECK FAIL", err)
    assert not failed or "--draft" in argv, failed
    if "--check" in argv:
        pass
    elif "--views" in argv:
        views(names("--views") or list(HOUSES), models, "--draft" in argv)
    else:
        for kk in only or list(models):
            build(kk, models[kk])
        if not only:
            write_data(models)
