"""R15 rig scaling plus shared anatomy (head, limbs, hands, boots) of the low-poly race figures."""
import json
import math
from pathlib import Path

from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

import lowpoly_lib as L
from lowpoly_lib import Geo, Surf, ball, hexc, loft, mix, mul, prism, ring, tube

V = Vector
REPO = Path(__file__).resolve().parents[3]
RIG = json.loads((REPO / "assets/specs/r15-reference-rig.json").read_text(encoding="utf-8"))
PARTS = ["Head", "UpperTorso", "LowerTorso"] + [s + p for s in ("Left", "Right") for p in
         ("UpperArm", "LowerArm", "Hand", "UpperLeg", "LowerLeg", "Foot")]
# child part -> (parent part, rig attachment)
JOINTS = {"UpperTorso": ("LowerTorso", "Waist"), "Head": ("UpperTorso", "Neck")}
for _s in ("Left", "Right"):
    JOINTS.update({_s + "UpperArm": ("UpperTorso", _s + "Shoulder"), _s + "LowerArm": (_s + "UpperArm", _s + "Elbow"),
                   _s + "Hand": (_s + "LowerArm", _s + "Wrist"), _s + "UpperLeg": ("LowerTorso", _s + "Hip"),
                   _s + "LowerLeg": (_s + "UpperLeg", _s + "Knee"), _s + "Foot": (_s + "LowerLeg", _s + "Ankle")})


def part_key(p):
    return p.replace("Left", "").replace("Right", "")


class Rig:
    """Reference rig with one (x, y, z) scale per part in Roblox axes; all positions in studs, Blender axes, feet z = 0."""

    def __init__(self, scales):
        self.s = {p: scales[part_key(p)] for p in PARTS}
        self.centre, self.pivot = {"LowerTorso": V((0, 0, 0))}, {}
        todo = dict(JOINTS)
        while todo:
            for ch, (pa, att) in list(todo.items()):
                if pa in self.centre:
                    self.pivot[ch] = self.centre[pa] + self.att(pa, att + "RigAttachment")
                    self.centre[ch] = self.pivot[ch] - self.att(ch, att + "RigAttachment")
                    del todo[ch]
        lift = -(self.centre["LeftFoot"].z - RIG["parts"]["LeftFoot"]["size"][1] / 2 * self.s["LeftFoot"][1])
        for d in (self.centre, self.pivot):
            for k in d:
                d[k] = d[k] + V((0, 0, lift))

    def att(self, part, name):
        a = RIG["parts"][part]["attachments"][name]
        s = self.s[part]
        return V((-a[0] * s[0], a[2] * s[2], a[1] * s[1]))

    def size(self, part):
        return [a * b for a, b in zip(RIG["parts"][part]["size"], self.s[part])]


# ---------------------------------------------------------------- torso rows
def row(z, w, f, b, cf=1.0, cb=0.93, mf=0.97, sf=0.64, sb=0.72, y=0.0, dz=(0, 0, 0, 0, 0, 0, 0)):
    """12-point body section from half points: front centre, chest, front side, side, back side, back, spine."""
    h = [(0, -f * cf), (.46 * w, -f * mf), (.86 * w, -f * sf), (w, 0), (.86 * w, b * sb), (.46 * w, b), (0, b * cb)]
    h = [V((x, yy + y, z + d)) for (x, yy), d in zip(h, dz)]
    return h + [V((-p.x, p.y, p.z)) for p in h[5:0:-1]]


def half(j):
    """Column index 0..6 of a mirrored 12-point section quad (0 = centre front)."""
    return j if j < 6 else 11 - j


# ---------------------------------------------------------------- limbs
def limb(g, x, y, secs, col, n=7, phase=0.25):
    """Vertical limb: secs = (z, rx, ry[, dx, dy]); point 0 radius means tip."""
    rs = []
    for s in secs:
        z, rx, ry = s[:3]
        dx, dy = (s[3], s[4]) if len(s) > 3 else (0, 0)
        c = V((x + dx, y + dy, z))
        rs.append([c] if rx == 0 else ring(c, rx, ry, n, phase))
    return loft(g, rs, col)


def hand(wrist, k, skin, curl="relaxed", nail=None, palmw=1.0, fr=1.0, glove=None, claw=None):
    """Left hand in the rest pose: fingers down, palm to -X, thumb to the front (-Y)."""
    g = Geo()
    W = V(wrist)

    def P(x, y, z):
        return W + V((x, y * palmw, z)) * k
    pc = glove or skin
    loft(g, [ring(P(0, 0, .05), .07 * k, .092 * k * palmw, 8), ring(P(.004, 0, -.045), .078 * k, .105 * k * palmw, 8),
             ring(P(.005, .002, -.13), .092 * k, .15 * k * palmw, 8), ring(P(.012, .004, -.225), .082 * k, .168 * k * palmw, 8),
             ring(P(.014, .004, -.29), .058 * k, .158 * k * palmw, 8)], pc)
    # ball of the thumb and heel of the hand give the palm a believable outline
    ball(g, P(-.045, -.085, -.11), (.06 * k, .07 * k, .095 * k), pc, 6)
    ball(g, P(-.04, .085, -.11), (.05 * k, .06 * k, .09 * k), pc, 6)
    A = {"relaxed": ((14, 40, 62), (20, 48, 72), (26, 56, 82), (32, 64, 92)),
         "open": ((4, 14, 24), (6, 16, 28), (8, 20, 32), (12, 26, 40)),
         "grip": ((22, 100, 172),) * 4, "fist": ((40, 125, 205),) * 4}[curl]
    ln = (.98, 1.08, 1.02, .82)
    for i in range(4):
        y = -.122 + .082 * i
        p = P(.012, y, -.262 - (.016 if i in (1, 2) else 0))
        pts, up = [p], (0, 1, 0)
        spread = (0 if curl in ("grip", "fist") else (-.10, -.03, .04, .12)[i])
        for a, sl in zip(A[i], (.13, .105, .085)):
            a = math.radians(a)
            p = p + V((-math.sin(a), spread, -math.cos(a))) * sl * ln[i] * k
            pts.append(p)
        r = .043 * k * fr * (1, 1.03, 1, .88)[i]
        full = [pts[0], pts[0].lerp(pts[1], .55), pts[1], pts[1].lerp(pts[2], .55), pts[2], pts[2].lerp(pts[3], .7), pts[3]]
        rr = [(r, r * 1.05), (r * .98, r * .95), (r * 1.06, r * 1.08), (r * .92, r * .9), (r * .97, r * .98), (r * .84, r * .8), (r * .45, r * .42)]
        fingc = skin
        tube(g, full, rr, (lambda a, b, i=i: (pc if glove and a < 2 else mul(fingc, 1 + .05 * (i % 2)))), 6, up, 0.5)
        ball(g, pts[0] + V((.03 * k, 0, .012 * k)), (.036 * k, .04 * k, .046 * k), pc, 6)
        d = (pts[3] - pts[2]).normalized()
        out = V((0, 1, 0)).cross(d) * -1
        if out.dot(pts[2] - (pts[0] + pts[3]) / 2) < 0:
            out = -out
        if claw:
            L.spike(g, pts[3] - d * .02 * k, d * .085 * k, r * .55, claw, 4)
        elif nail:
            c = pts[2].lerp(pts[3], .72) + out * r * .74
            s = V((0, 1, 0)) * r * .55
            prism(g, [c - s - d * r * .8, c + s - d * r * .8, c + s * .8 + d * r * .7, c - s * .8 + d * r * .7], out * .008 * k, nail)
    if curl in ("grip", "fist"):
        t = [P(-.03, -.10, -.06), P(-.075, -.165, -.13), P(-.13, -.185, -.225), P(-.195, -.14, -.30), P(-.215, -.09, -.33)]
    else:
        t = [P(-.03, -.09, -.05), P(-.055, -.165, -.125), P(-.07, -.205, -.225), P(-.09, -.215, -.31), P(-.10, -.21, -.355)]
    r = .05 * k * fr
    tube(g, t, [r * 1.1, r * 1.15, r * 1.0, r * .85, r * .4], lambda a, b: pc if glove and a < 2 else skin, 6, (1, 0, 0))
    if claw:
        L.spike(g, t[-1], (t[-1] - t[-2]).normalized() * .08 * k, r * .5, claw, 4)
    return g


GRIP = V((-.112, 0, -.292))  # handle centre in hand units, multiplied by the hand size k


def boot_foot(an, x, fl, hl, w, col, sole, toe=None, h=None, toeup=0.0, out=5.0, square=1.0):
    """Left foot/boot around ankle pivot `an`: fl length forward, hl length back, w half width."""
    g = Geo()
    h = h or an.z + 0.10
    ca, sa = math.cos(math.radians(out)), math.sin(math.radians(out))

    def sec(q, ww, hh, y0=0.055, rise=0.0):
        y = hl - (hl + fl) * q
        pts = [(-.82, 0), (.82, 0), (1.02, .30), (.80, .74), (.30, 1.0), (-.36, 1.0), (-.84, .74), (-1.0, .30)]
        o = []
        for a, b in pts:
            xx, yy = a * ww, y
            o.append(V((x + xx * ca - yy * sa, an.y + xx * sa + yy * ca, y0 + rise + (hh - y0) * b)))
        return o
    S = [(0, .62, .62), (.10, .82, .98), (.32, .90, 1.0), (.47, .92, .80), (.62, 1.0, .60), (.80, 1.0 * square, .47), (.93, .82 * square, .36), (1.0, .50 * square, .24)]
    rs = [sec(q, w * a, max(.09, h * b), rise=toeup * max(0, q - .6) / .4) for q, a, b in S]
    loft(g, rs, lambda i, j: (toe if toe and i >= 5 else col))
    so = []
    for q, a, b in S:
        y = hl + .025 - (hl + fl + .06) * q
        ww, rz = w * a * 1.07 + .012, toeup * max(0, q - .6) / .4
        so.append([V((x + sx * ww * ca - y * sa, an.y + sx * ww * sa + y * ca, zz + (rz if zz > 0 else rz * .6))) for sx, zz in ((-1, 0), (1, 0), (1, .075), (-1, .075))])
    loft(g, so, sole)
    return g


# ---------------------------------------------------------------- head
# Half sections (x, y, z) in head units: chin at z = 0, crown at 1, front -Y. Columns run from the centre front
# over the nose side, inner/outer eye, cheek and ear to the back centre.
HEAD_ROWS = [
    [(0, -.10, .10), (.07, -.10, .10), (.13, -.06, .11), (.17, .0, .13), (.19, .06, .16), (.19, .12, .18), (.15, .24, .17), (0, .29, .16)],
    [(0, -.35, .0), (.095, -.335, .0), (.165, -.215, .045), (.225, -.09, .10), (.27, .02, .165), (.27, .10, .20), (.20, .28, .18), (0, .34, .17)],
    [(0, -.395, .075), (.105, -.375, .075), (.195, -.255, .115), (.255, -.12, .175), (.30, .0, .245), (.29, .10, .26), (.22, .31, .24), (0, .375, .23)],
    [(0, -.365, .15), (.10, -.345, .15), (.205, -.265, .18), (.275, -.14, .245), (.318, .0, .32), (.31, .11, .33), (.24, .33, .32), (0, .395, .31)],
    [(0, -.395, .215), (.10, -.365, .215), (.21, -.275, .25), (.29, -.155, .315), (.33, .0, .39), (.325, .115, .40), (.26, .345, .40), (0, .41, .39)],
    [(0, -.405, .30), (.075, -.375, .30), (.205, -.315, .335), (.315, -.185, .39), (.342, .0, .45), (.337, .12, .46), (.275, .355, .47), (0, .42, .47)],
    [(0, -.40, .40), (.07, -.355, .40), (.195, -.335, .425), (.325, -.21, .455), (.348, .0, .50), (.342, .125, .52), (.285, .36, .55), (0, .425, .55)],
    [(0, -.395, .475), (.07, -.325, .475), (.17, -.307, .48), (.295, -.235, .495), (.348, -.02, .56), (.342, .125, .58), (.285, .36, .62), (0, .425, .62)],
    [(0, -.405, .56), (.07, -.335, .555), (.17, -.315, .56), (.29, -.245, .565), (.345, -.03, .62), (.34, .125, .65), (.28, .355, .70), (0, .415, .70)],
    [(0, -.42, .60), (.08, -.425, .61), (.19, -.395, .63), (.30, -.275, .625), (.34, -.05, .68), (.333, .12, .72), (.265, .335, .78), (0, .39, .78)],
    [(0, -.405, .75), (.10, -.395, .75), (.20, -.345, .745), (.285, -.24, .74), (.322, -.04, .78), (.31, .12, .81), (.235, .29, .87), (0, .335, .87)],
    [(0, -.32, .88), (.10, -.31, .88), (.185, -.26, .87), (.25, -.17, .87), (.275, .0, .89), (.26, .12, .90), (.185, .22, .945), (0, .25, .95)],
    [(0, -.12, .975), (.07, -.11, .975), (.12, -.08, .97), (.15, -.03, .965), (.16, .03, .965), (.15, .08, .97), (.10, .13, .98), (0, .14, .985)],
]


class Head:
    def __init__(self, base, H, skin, wx=1.0, wy=1.0, warp=None, tint=None, fwd=0.0):
        """base = chin height point on the axis; tint(row, col) -> colour override or None."""
        self.g, self.base, self.H, self.skin = Geo(), V(base) + V((0, -fwd, 0)), H, skin
        self.wx, self.wy, self.warp = wx, wy, warp
        rows = []
        for r in HEAD_ROWS:
            h = [self.P(*p) for p in r]
            rows.append(h + [self.P(-p[0], p[1], p[2]) for p in r[6:0:-1]])

        def col(i, j):
            c = j if j < 7 else 13 - j
            t = tint(i, c) if tint else None
            return t if t is not None else skin
        loft(self.g, rows, col)
        self.tree = self.g.bvh()
        self.mid = self.P(0, .02, .58)

    def P(self, x, y, z):
        s = 1 if x >= 0 else -1
        p = V((abs(x), y, z))
        if self.warp:
            p = self.warp(p)
        return self.base + V((s * p.x * self.wx, p.y * self.wy, p.z)) * self.H

    def face(self, x, z, off=0.0):
        """Point (and normal) on the face in front of head-unit coordinates (x, z)."""
        q = self.P(x, 0, z)
        hit, nr, _, _ = self.tree.ray_cast(V((q.x, self.base.y - 3, q.z)), V((0, 1, 0)))
        if hit is None:
            hit, nr = self.P(x, -.3, z), V((0, -1, 0))
        return hit + V((0, -off * self.H, 0)), nr

    def sk(self, az, el, off=0.0):
        """Point on the head at azimuth (0 front, 90 = +X) and elevation, as seen from the skull centre."""
        a, e = math.radians(az), math.radians(el)
        d = V((math.sin(a) * math.cos(e), -math.cos(a) * math.cos(e), math.sin(e)))
        hit, nr, _, _ = self.tree.ray_cast(self.mid + d * 3, -d)
        if hit is None:
            hit = self.mid + d * .3 * self.H
        return hit + d * off * self.H, d

    # ---- features
    def eye(self, iris, x=.170, z=.518, w=.066, h=.036, lid="#3a2418", white="#f1ece0", yaw=16, tilt=5, lidh=.020,
            irisr=.034, pupil="#120d0b", low=None, top=.55):
        H = self.H
        for s in (1, -1):
            c, _ = self.face(s * x, z, .004)
            n = V((s * math.sin(math.radians(yaw)), -math.cos(math.radians(yaw)), 0))
            u = V((0, 0, 1)).cross(n) * -s   # towards the outer corner
            if u.x * s < 0:
                u = -u
            up = V((0, 0, 1))
            ct, st = math.cos(math.radians(tilt)), math.sin(math.radians(tilt))
            u, up = u * ct + up * st, up * ct - u * st

            def Q(a, b, o):
                return c + (u * a + up * b + n * o) * H
            alm = [(-w, -h * .25), (-w * .45, h * .78), (w * .35, h), (w * .85, h * .45), (w, h * .05), (w * .45, -h * .8), (-w * .4, -h * .85)]
            loft(self.g, [[Q(a, b, -.05) for a, b in alm], [Q(a, b, .004) for a, b in alm], [Q(a * .55, b * .55, .016) for a, b in alm]], white)
            r = irisr

            def disc(rr, o, col, cx=-.002, cy=.002, cut=h * top):
                pts = []
                for i in range(8):
                    a = 2 * math.pi * (i + .5) / 8
                    pts.append((cx + rr * math.cos(a), max(-h * .82, min(cut, cy + rr * math.sin(a)))))
                loft(self.g, [[Q(a, b, .004) for a, b in pts], [Q(a, b, o) for a, b in pts]], col)
            disc(r, .0190, mul(iris, .45))
            disc(r * .80, .0205, iris)
            disc(r * .42, .0220, pupil)
            gl = [(-.016, .010), (-.004, .010), (-.004, .022), (-.016, .022)]
            loft(self.g, [[Q(a, min(b, h * top), .010) for a, b in gl], [Q(a, min(b, h * top), .0235) for a, b in gl]], "#ffffff")
            # upper lid: dark wedge following the almond; lower lid: skin-toned ledge
            top_l = [(-w * 1.12, -h * .30), (-w * .5, h * .70), (w * .35, h * .92), (w * .9, h * .40), (w * 1.22, h * .02)]
            rs = []
            for i, (a, b) in enumerate(top_l):
                k = (.35, 1, 1, .9, .3)[i] * lidh
                rs.append([Q(a, b - k * .30, -.02), Q(a, b - k * .30, .022), Q(a, b + k * .75, .026), Q(a, b + k * 1.1, -.02)])
            loft(self.g, rs, lid)
            rs = []
            for i, (a, b) in enumerate(top_l):
                k = (.35, 1, 1, .9, .3)[i] * lidh
                rs.append([Q(a, b + k * .7, -.03), Q(a, b + k * .7, .024), Q(a, b + k * 1.9, .022), Q(a, b + k * 2.6, -.03)])
            loft(self.g, rs, mul(self.skin, .86))
            lo = [(-w * .95, -h * .45), (-w * .4, -h * .98), (w * .45, -h * .95), (w * 1.0, -h * .1)]
            rs = []
            for i, (a, b) in enumerate(lo):
                k = (.4, 1, 1, .4)[i] * .016
                rs.append([Q(a, b - k, -.02), Q(a, b - k, .006), Q(a, b, .014), Q(a, b + k * .3, -.02)])
            loft(self.g, rs, low or mul(self.skin, .78))

    def brows(self, col, x0=.045, x1=.285, z0=.592, z1=.64, z2=.618, t=.026, out=.03):
        for s in (1, -1):
            pts = [(x0, z0, .75), (x0 + (x1 - x0) * .35, z0 + (z1 - z0) * .75, 1.15), (x0 + (x1 - x0) * .7, z1, .95), (x1, z2, .25)]
            rs = []
            for x, z, k in pts:
                a, _ = self.face(s * x, z - t * k * .8, out * .6)
                b, _ = self.face(s * x, z, out)
                c, _ = self.face(s * x, z + t * k, out * .45)
                d = V((0, .06 * self.H, 0))
                rs.append([a + d, a, b, c, c + d])
            loft(self.g, rs, lambda i, j: (mul(col, .7), mul(col, .8), mul(col, 1.15), col, col)[j])

    def nose(self, w=.062, tip=(-.555, .355), bridge=.030, top=.585, base=.292, hump=0.0, col=None, flat=1.0, nost=None):
        col = col or self.skin
        P = self.P
        y0 = -.40
        rows = []

        def sec(z, hw, yf, bw):
            yb = -.31
            return [P(-bw, yb, z), P(-hw * 1.0, yf * .35 + y0 * .65 + .0, z), P(-hw * .42, yf, z), P(hw * .42, yf, z), P(hw * 1.0, yf * .35 + y0 * .65, z), P(bw, yb, z)]
        ty, tz = tip
        rows.append(sec(top, bridge * .95, -.418, bridge * 1.5))
        rows.append(sec(top - (top - tz) * .40, bridge * 1.02, -.418 + (ty + .418) * .42 - hump, bridge * 1.9))
        rows.append(sec(tz + .035, w * .72, ty + .02, w * 1.2))
        rows.append(sec(tz - .012, w * .98, ty, w * 1.35))
        rows.append([P(-w * 1.35, -.31, base), P(-w * .98, y0 - .035, base), P(-w * .35, ty + .055, base), P(w * .35, ty + .055, base), P(w * .98, y0 - .035, base), P(w * 1.35, -.31, base)])
        sh = (mul(col, .84), mul(col, .92), mul(col, 1.1), mul(col, .92), mul(col, .84), col)
        loft(self.g, rows, lambda i, j: (mul(col, .66) if False else sh[j % 6]))
        # wings and nostrils
        for s in (1, -1):
            c = P(s * w * .92, y0 - .035, base + .032)
            ball(self.g, c, (.030 * self.H * w / .062, .042 * self.H, .030 * self.H * w / .062), mul(col, .92), 6)
            a = P(s * w * .52, y0 - .068, base + .004)
            H = self.H * w / .062
            prism(self.g, [a + V((-.018, -.02, 0)) * H, a + V((.018, -.02, 0)) * H, a + V((.016, .022, 0)) * H, a + V((-.016, .022, 0)) * H], V((0, 0, -.006)) * H, nost or mul(col, .3))

    def mouth(self, z=.205, w=.092, col=None, line="#3c1c16", drop=.008, full=1.0):
        col = col or mix(self.skin, "#8a3b30", .45)
        H = self.H
        xs = (-1, -.5, 0, .5, 1)
        for up in (1, 0):
            rs = []
            for i, a in enumerate(xs):
                e = 1 - abs(a) ** 1.6
                zc = z - drop * abs(a) ** 2
                hgt = (.026 * e + .003) * full
                if up:
                    zz = (zc - .001, zc + hgt * .55, zc + hgt * (.9 if a == 0 else 1.05))
                else:
                    zz = (zc + .001, zc - hgt * .65, zc - hgt * 1.35)
                o = .022 * e + .004
                p = [self.face(a * w, zz[0], o)[0], self.face(a * w, zz[1], o * 1.05)[0], self.face(a * w, zz[2], .001)[0]]
                b = V((0, .05 * H, 0))
                rs.append([p[0] + b, p[0], p[1], p[2], p[2] + b])
            loft(self.g, rs, (lambda i, j: mul(col, .80)) if up else (lambda i, j: mul(col, 1.08 if j < 2 else .95)))
        rs = []
        for a in (-1.12, -.5, 0, .5, 1.12):
            e = 1 - min(1, abs(a)) ** 1.6
            zc = z - drop * abs(a) ** 2
            o = .024 * e + .005
            t = .0055 if abs(a) < 1 else .002
            p, q = self.face(a * w, zc - t, o)[0], self.face(a * w, zc + t, o)[0]
            b = V((0, .05 * H, 0))
            rs.append([p + b, p, q, q + b])
        loft(self.g, rs, line)

    def ear(self, kind="round", col=None, L_=.0, z=.47, y=.03, ring_=None):
        col = col or self.skin
        for s in (1, -1):
            if kind == "round":
                out = [(-.045, -.09), (-.06, .0), (-.05, .075), (.0, .115), (.055, .10), (.08, .04), (.05, -.04), (.0, -.11)]
                lift = [0, .02, .035, .05, .06, .06, .04, .015]
            else:
                q = L_
                out = [(-.05, -.09), (-.06, .0), (-.045, .075), (.02 + q * .30, .11 + q * .42), (.08 + q * .75, .115 + q), (.10 + q * .42, .05 + q * .38), (.075, -.02), (.01, -.115)]
                lift = [0, .02, .03, .05 + q * .25, .05 + q * .62, .06 + q * .32, .04, .015]
            c0 = self.P(.338 * s, y, z)
            H = self.H

            def Q(a, b, o):
                return c0 + V((s * o, a, b)) * H
            rim = [Q(a, b, l) for (a, b), l in zip(out, lift)]
            rim2 = [Q(a, b, l + .028) for (a, b), l in zip(out, lift)]
            cx, cy = sum(a for a, _ in out) / 8, sum(b for _, b in out) / 8
            cl = sum(lift) / 8
            inner = [Q(a + (cx - a) * .32, b + (cy - b) * .32, l + (cl - l) * .32 + .024) for (a, b), l in zip(out, lift)]
            deep = [Q(a + (cx - a) * .55, b + (cy - b) * .55, l + (cl - l) * .55 + .002) for (a, b), l in zip(out, lift)]
            bk = [Q(a * .6, b * .6, -.03) for a, b in out]
            loft(self.g, [bk, rim, rim2, inner, deep], lambda i, j: (mul(col, .8), mul(col, .92), mul(col, 1.05), mul(col, .7), mul(col, .55))[min(i, 4)])

    def cap(self, col, rows=((0, 24, 0), (40, 20, 0), (75, 2, 0), (110, -18, 0), (150, -34, 0), (180, -38, 0)), off=.045, seed=3, vary=.22):
        """Faceted hair base: closed shell over the skull; rows = hairline (azimuth, elevation, -) per side."""
        az = [0, 24, 48, 72, 96, 114, 130, 146, 162, 180]
        nf = 2 * (len(az) - 1)
        full = az + [-a for a in az[-2:0:-1]]

        def line(a):
            a = abs(a)
            for (a0, e0, _), (a1, e1, _) in zip(rows, rows[1:]):
                if a <= a1:
                    return e0 + (e1 - e0) * (a - a0) / (a1 - a0)
            return rows[-1][1]
        rs = [[self.sk(a, line(a), -.03)[0] for a in full], [self.sk(a, line(a) + 1, off * .55)[0] for a in full]]
        for q, k in ((.3, 1.0), (.62, 1.1), (.86, 1.05)):
            rs.append([self.sk(a, line(a) + (88 - line(a)) * q, off * (k + .35 * (L.rnd(abs(a), q, seed) - .5)))[0] for a in full])
        rs.append([self.sk(0, 89.5, off * 1.05)[0]])
        loft(self.g, rs, lambda i, j: mul(col, .72 if i == 0 else 1.01 - vary / 2 + vary * L.rnd(min(j, nf - 1 - j), i, seed)))

    def strand(self, path, w, h, col, tip=0.0, start=.55, twist=0.0, col2=None):
        """Hair lock over the skull; path = (az, el, off) in degrees and head units."""
        pts, nr = [], []
        for a, e, o in path:
            p, d = self.sk(a, e, o)
            pts.append(p)
            nr.append(d)
        L.lock(self.g, pts, nr, w * self.H, h * self.H, col, tip, start, twist, col2)
