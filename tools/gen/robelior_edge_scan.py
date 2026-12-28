"""Edge scan for assembled RobelioR scenes: where can a player walk or jump off something he should not?

Works on the collision proxies only (convex volumes, never the visual meshes), rasterised to 1 stud columns. Every solid and
every lava-* volume is widened by the body radius (1 stud), so the player is a point: he still stands while his centre is up to
1 stud past an edge, and does not fit through gaps under 2 studs. Overlapping solids are merged, so floors inside rock do not
exist. Used by robelior_rock_scenes.edge_check.

Moves, starting on the given route points:
  walk   to a neighbour column up to 2 studs higher or lower
  fall   walk off an edge at 16 studs/s and keep going (gravity 196.2); every floor below the path counts as a landing
  jump   (not from faces over 80 degrees) 8.4 studs (elf, the highest race jump), same flight; the path is an upper envelope, so it reaches slightly too far
Rules (a spot is one standing column):
  drop   walking off falls more than 16.5 studs
  lava   walking off falls into a lava-* volume
  trap   a walk, fall or jump ends where no way leads back to the route. The way back is judged strictly: jumps of 7.2 studs
         to a floor at most 2 studs away (4 studs if it is at most 5 studs higher) that is not steeper than 60 degrees, never through lava
The tops of rails (also mine supports used as a railing), lava banks, pool rims and the bridge pier standing in the lava are
guards or lava structures themselves: whoever jumps onto one has left the walkway on purpose, so
drop and lava are not reported from there (trap still is). Jumping over a 4 stud rail is therefore allowed as long as there is a
way back; `jump_lava` counts how many spots allow a deliberate jump into lava, for information only.
LIMITS: 1 stud raster and 8 directions, no gear, dashes or knock-back, nothing is simulated in Roblox.
"""
from __future__ import annotations

import numpy as np

STEP, JUMP, JUMP_BACK, HEAD, SPEED, G, MAX_DROP = 2.0, 8.4, 7.2, 5.0, 16.0, 196.2, 16.5
DIRS = ((1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (1, -1), (-1, 1), (-1, -1))
GUARD_TOPS = ("rail", "beam@mine_support", "bank", "side-", "front", "flank-front", "pier")


class Grid:
    """columns of merged solid intervals; volumes = [(name, [(nx, ny, nz, d)], lo, hi)] with n.p <= d inside"""

    def __init__(self, solids, lava, bounds, radius=1.0):
        self.x0, self.x1, self.y0, self.y1 = bounds
        self.nx, self.ny = self.x1 - self.x0, self.y1 - self.y0
        self.names = [s[0] for s in solids]
        col, lo, hi, src, steep = self._raster(solids, radius)
        order = np.lexsort((lo, col))
        col, lo, hi, src, steep = (a[order] for a in (col, lo, hi, src, steep))
        big = 1e5
        run = np.maximum.accumulate(hi + col * big)
        new = np.ones(len(col), bool)
        new[1:] = (col[1:] != col[:-1]) | (lo[1:] + col[1:] * big > run[:-1] + 0.35)      # gaps under 0.35 studs are closed
        grp = np.cumsum(new) - 1
        last = np.lexsort((steep, hi, grp))                                               # highest top of every merged interval
        end = np.append(np.flatnonzero(np.diff(grp[last])), len(last) - 1)
        top = last[end]
        first = np.flatnonzero(new)
        gcol = col[first]
        start = np.ones(len(gcol), bool)
        start[1:] = gcol[1:] != gcol[:-1]
        k = np.arange(len(gcol)) - np.maximum.accumulate(np.where(start, np.arange(len(gcol)), 0))
        self.K = int(k.max()) + 2
        n = self.nx * self.ny
        self.lo, self.hi = np.full((n, self.K), np.inf), np.full((n, self.K), np.inf)
        self.src, self.steep = np.full((n, self.K), -1), np.ones((n, self.K))
        self.lo[gcol, k], self.hi[gcol, k], self.src[gcol, k], self.steep[gcol, k] = lo[first], hi[top], src[top], steep[top]
        lc, ll, lh, _s, _t = self._raster(lava, radius)
        order = np.argsort(lc, kind="stable")
        lc, ll, lh = lc[order], ll[order], lh[order]
        cnt = np.arange(len(lc)) - np.searchsorted(lc, lc)
        self.L = int(cnt.max()) + 1 if len(cnt) else 1
        self.llo, self.lhi = np.full((n, self.L), np.inf), np.full((n, self.L), -np.inf)
        self.llo[lc, cnt], self.lhi[lc, cnt] = ll, lh
        up = np.append(self.lo[:, 1:], np.full((n, 1), np.inf), axis=1)
        self.room = up - np.where(np.isfinite(self.hi), self.hi, 0)
        self.slick = self.steep < 0.1736                # over 80 degrees: a body slides off, it cannot jump from there
        self.ok = np.isfinite(self.hi) & (self.room >= HEAD)

    def _raster(self, vols, r):
        out = [[], [], [], [], []]
        for s, (_n, planes, blo, bhi) in enumerate(vols):
            i0, i1 = max(int(np.floor(blo[0] - r)) - self.x0, 0), min(int(np.ceil(bhi[0] + r)) - self.x0, self.nx)
            j0, j1 = max(int(np.floor(blo[1] - r)) - self.y0, 0), min(int(np.ceil(bhi[1] + r)) - self.y0, self.ny)
            if i0 >= i1 or j0 >= j1:
                continue
            I, J = (a.ravel() for a in np.meshgrid(np.arange(i0, i1), np.arange(j0, j1), indexing="ij"))
            x, y = I + self.x0 + 0.5, J + self.y0 + 0.5
            zl, zh, st = np.full(len(x), float(blo[2])), np.full(len(x), float(bhi[2])), np.ones(len(x))
            keep = (x > blo[0] - r) & (x < bhi[0] + r) & (y > blo[1] - r) & (y < bhi[1] + r)
            for a, b, c, d in planes:
                rest = d + r * np.hypot(a, b) - a * x - b * y
                if abs(c) < 1e-4:
                    keep &= rest > 0
                elif c > 0:
                    z = rest / c
                    st = np.where(z < zh, c, st)
                    zh = np.minimum(zh, z)
                else:
                    zl = np.maximum(zl, rest / c)
            keep &= zh > zl + 0.05
            m = int(keep.sum())
            for lst, v in zip(out, ((I * self.ny + J)[keep], zl[keep], zh[keep], np.full(m, s), st[keep])):
                lst.append(v)
        kinds = (int, float, float, int, float)
        return [np.concatenate(v) if v else np.zeros(0, t) for v, t in zip(out, kinds)]

    def shift(self, c, dx, dy):
        """neighbour column and a mask of those inside the grid"""
        i, j = c // self.ny + dx, c % self.ny + dy
        return np.clip(i, 0, self.nx - 1) * self.ny + np.clip(j, 0, self.ny - 1), (i >= 0) & (i < self.nx) & (j >= 0) & (j < self.ny)

    def below(self, c, z):
        """index of the highest interval of column c that starts below z (-1 = none)"""
        return (self.lo[c] < z[:, None]).sum(1) - 1

    def in_lava(self, c, z0, z1):
        return ((self.llo[c] < z1[:, None]) & (self.lhi[c] > z0[:, None])).any(1)

    def xyz(self, node):
        c, k = divmod(int(node), self.K)
        return c // self.ny + self.x0 + 0.5, c % self.ny + self.y0 + 0.5, float(self.hi[c, k])

    def node(self, x, y, z):
        c = int(np.floor(x) - self.x0) * self.ny + int(np.floor(y) - self.y0)
        k = np.where(self.ok[c], np.abs(np.where(np.isfinite(self.hi[c]), self.hi[c], 1e9) - z), 1e9)
        assert k.min() < 1.5, f"route point {x, y, z} has no floor"
        return c * self.K + int(k.argmin())


def _walk(g, nodes, d):
    """(target node or -1, is an edge) for one step in direction d; an edge is a free step onto air"""
    c, z = nodes // g.K, g.hi.ravel()[nodes]
    c2, inside = g.shift(c, *d)
    k = g.below(c2, z + STEP)
    kk = np.maximum(k, 0)
    h = g.hi[c2, kk]
    free = inside & (k >= 0) & (h <= z + STEP) & (np.append(g.lo, np.full((len(g.lo), 1), np.inf), 1)[c2, kk + 1] - np.maximum(z, h) >= HEAD)
    flat = free & (h >= z - STEP) & g.ok[c2, kk]
    return np.where(flat, c2 * g.K + kk, -1), free & ~flat


def _fly(g, nodes, d, jump):
    """every landing of a flight: arrays (source index, landing node or -1 when it passes lava, flown studs)"""
    out = [[], [], []]
    act, c = np.arange(len(nodes)), nodes // g.K
    z0 = g.hi.ravel()[nodes]
    apex = z0 + np.minimum(jump, np.maximum(g.room.ravel()[nodes] - HEAD, 0))
    hang = np.sqrt(2 * np.maximum(apex - z0, 0) / G)
    ln = float(np.hypot(*d))
    for s in range(1, 60):
        if not len(act):
            break
        t0, t1 = (s - 1) * ln / SPEED, s * ln / SPEED
        zin = apex[act] - G / 2 * np.maximum(t0 - hang[act], 0) ** 2
        zout = apex[act] - G / 2 * np.maximum(t1 - hang[act], 0) ** 2
        c, inside = g.shift(c, *d)
        k = g.below(c, zin + HEAD)
        kk = np.maximum(k, 0)
        h = g.hi[c, kk]
        free = inside & (k >= 0) & (h <= zin + 0.01)
        act, c, kk, h, zin, zout = (a[free] for a in (act, c, kk, h, zin, zout))
        hot = g.in_lava(c, h + 0.05, zin)
        land = np.where(hot, -1, np.where(g.ok[c, kk], c * g.K + kk, -2))
        for lst, v in zip(out, (act, land, np.full(len(act), s * ln))):
            lst.append(v)
        on = zout > h
        act, c = act[on], c[on]
    return [np.concatenate(v) if v else np.zeros(0, int) for v in out]


def _edge_nodes(g, nodes):
    """nodes with at least one direction that is not a plain step (only from there a jump leads somewhere new)"""
    m = np.zeros(len(nodes), bool)
    for d in DIRS:
        m |= _walk(g, nodes, d)[0] < 0
    return nodes[m & ~g.slick.ravel()[nodes]]


def _hot(g, nodes):
    z = g.hi.ravel()[nodes]
    return g.in_lava(nodes // g.K, z + 0.05, z + HEAD)


def _reach(g, start, any_fall):
    """all nodes a player gets to; any_fall = also by jumping off heights above MAX_DROP. Returns
    (nodes, the node each one was first reached from)"""
    parent = np.full(g.hi.size, -1)
    seen = np.zeros(g.hi.size, bool)
    front = np.unique(start)
    seen[front] = True
    hz = g.hi.ravel()
    while len(front):
        nxt, frm = [], []
        rim = _edge_nodes(g, front)
        for d in DIRS:
            t, edge = _walk(g, front, d)
            nxt.append(t[t >= 0]), frm.append(front[t >= 0])
            for src, jump in ((front[edge], 0.0), (rim, JUMP)):
                a, land, _s = _fly(g, src, d, jump)
                good = land >= 0
                a, land = a[good], land[good]
                if not any_fall:
                    keep = hz[src[a]] - hz[land] <= MAX_DROP
                    a, land = a[keep], land[keep]
                nxt.append(land), frm.append(src[a])
        nxt, first = np.unique(np.concatenate(nxt), return_index=True)
        frm = np.concatenate(frm)[first]
        parent[nxt[~seen[nxt]]] = frm[~seen[nxt]]
        nxt = nxt[~seen[nxt]]
        nxt = nxt[~_hot(g, nxt)]
        seen[nxt] = True
        front = nxt
    return np.flatnonzero(seen), parent


def _way_in(g, parent, node, last=14):
    """the last steps on the shortest way from the route to a node, only where the height or the direction changes"""
    way = [int(node)]
    while parent[way[-1]] >= 0:
        way.append(int(parent[way[-1]]))
    pts = [[round(v, 1) for v in g.xyz(n)] for n in way[::-1]]
    keep = [p for i, p in enumerate(pts) if i in (0, len(pts) - 1) or abs(p[2] - pts[i - 1][2]) > 2 or abs(p[2] - pts[i + 1][2]) > 2]
    return keep[-last:]


def _way_back(g, nodes, start):
    """mask over all nodes: from here the route can be reached again (strict moves)"""
    S, T = [], []
    hz, steep = g.hi.ravel(), g.steep.ravel() < 0.5
    rim = _edge_nodes(g, nodes)
    for d in DIRS:
        t, edge = _walk(g, nodes, d)
        m = t >= 0
        S.append(nodes[m]), T.append(t[m])
        a, land, _s = _fly(g, nodes[edge], d, 0.0)
        m = land >= 0
        S.append(nodes[edge][a[m]]), T.append(land[m])
        flat = rim[~steep[rim]]
        a, land, s = _fly(g, flat, d, JUMP_BACK)
        rise = hz[np.maximum(land, 0)] - hz[flat[a]]
        m = (land >= 0) & ((s <= 2.0) | ((s <= 4.0) & (rise <= 5.0)))
        a, land = a[m], land[m]
        m = ~steep[land]
        S.append(flat[a[m]]), T.append(land[m])
    S, T = np.concatenate(S), np.concatenate(T)
    order = np.argsort(T, kind="stable")
    S, T = S[order], T[order]
    back = np.zeros(g.hi.size, bool)
    front = np.unique(start)
    back[front] = True
    while len(front):
        a, b = np.searchsorted(T, front), np.searchsorted(T, front, side="right")
        idx = np.concatenate([np.arange(p, q) for p, q in zip(a, b) if q > p] or [np.zeros(0, int)])
        front = np.unique(S[idx])
        front = front[~back[front]]
        front = front[~_hot(g, front)]
        back[front] = True
    return back


def _clusters(g, found, parent):
    """group reported spots (node -> (drop, landing)) that are at most 3 studs apart and 4 studs in height"""
    todo, out = {n: g.xyz(n) for n in found}, []
    cells = {}
    for n, (x, y, _z) in todo.items():
        cells.setdefault((int(x // 3), int(y // 3)), []).append(n)
    while todo:
        n0 = next(iter(todo))
        grp, stack = [(n0, todo.pop(n0))], [n0]
        while stack:
            x, y, z = g.xyz(stack.pop())
            for i in range(-1, 2):
                for j in range(-1, 2):
                    for m in cells.get((int(x // 3) + i, int(y // 3) + j), ()):
                        if m in todo and abs(todo[m][2] - z) <= 4:
                            grp.append((m, todo.pop(m)))
                            stack.append(m)
        worst = max(grp, key=lambda q: found[q[0]][0])
        xs, ys, zs = zip(*(p for _n, p in grp))
        c, k = divmod(int(worst[0]), g.K)
        out.append({"spots": len(grp), "x": [min(xs), max(xs)], "y": [min(ys), max(ys)], "z": [round(min(zs), 1), round(max(zs), 1)],
                    "worst_at": [round(v, 1) for v in worst[1]], "worst_drop": round(found[worst[0]][0], 1), "lands_at": found[worst[0]][1],
                    "stands_on": g.names[g.src[c, k]], "way_in": _way_in(g, parent, worst[0])})
    return sorted(out, key=lambda q: -q["spots"])


def scan(solids, lava, bounds, starts):
    """returns counts, the grouped edges per rule and `spots`: every single spot as (x, y, z, deepest drop, where it lands)"""
    g = Grid(solids, lava, bounds)
    start = np.array([g.node(*p) for p in starts])
    hz = g.hi.ravel()
    (near, pn), (far, pf) = _reach(g, start, False), _reach(g, start, True)
    back = _way_back(g, far, start)
    guard = np.array([any(n.startswith(p) for p in GUARD_TOPS) for n in g.names] + [False])
    walkers = near[~guard[g.src.ravel()[near]] & ~g.slick.ravel()[near]]
    drop, lavaf, trap, jl = {}, {}, {}, set()

    def note(dst, node, dz, land):
        if node not in dst or dz > dst[node][0]:
            dst[node] = (float(dz), None if land < 0 else [round(v, 1) for v in g.xyz(land)])
    rim = _edge_nodes(g, far)
    for d in DIRS:
        _t, edge = _walk(g, walkers, d)
        src = walkers[edge]
        a, land, _s = _fly(g, src, d, 0.0)
        for i in np.flatnonzero(land == -1):
            note(lavaf, src[a[i]], 0.0, -1)
        dz = np.where(land >= 0, hz[src[a]] - hz[np.maximum(land, 0)], 0)
        for i in np.flatnonzero(dz > MAX_DROP):
            note(drop, src[a[i]], dz[i], land[i])
        src = rim[back[rim]]
        a, land, _s = _fly(g, src, d, JUMP)
        jl.update(src[a[land == -1]].tolist())
        bad = (land >= 0) & ~back[np.maximum(land, 0)]
        for i in np.flatnonzero(bad):
            note(trap, src[a[i]], hz[src[a[i]]] - hz[land[i]], land[i])
    stuck = far[~back[far]]
    return {"floor_spots_reachable": len(near), "floor_spots_reachable_with_deliberate_falls": len(far),
            "drop_spots": len(drop), "lava_spots": len(lavaf), "trap_spots": len(trap), "floor_spots_without_way_back": len(stuck),
            "jump_lava_spots_info": len(jl), "drop": _clusters(g, drop, pn), "lava": _clusters(g, lavaf, pn), "trap": _clusters(g, trap, pf),
            "no_way_back_areas": _clusters(g, {int(n): (0.0, None) for n in stuck}, pf),
            "spots": {kind: [(*g.xyz(n), v[0], v[1]) for n, v in d.items()] for kind, d in (("drop", drop), ("lava", lavaf), ("trap", trap))},
            "ok": not drop and not lavaf and not trap}
