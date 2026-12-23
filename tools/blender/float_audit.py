"""Floating-part audit: splits each surprise .blend mesh into loose islands and reports islands that are not connected
(bbox overlap within 3 cm) to the ground chain (an island touching z <= 6 cm, directly or through other islands).
  mise run assets run tools/blender/float_audit.py -- <asset id> [...]
"""
import sys
from pathlib import Path

import bmesh
import bpy

ids = sys.argv[sys.argv.index("--") + 1:]
TOL = 0.03
for aid in ids:
    bpy.ops.wm.open_mainfile(filepath=str(Path("assets/source") / f"{aid}.blend"))
    # the source is in studs after save (1 unit = 1 stud = 0.28 m): work in metres
    k = 0.28   # world coordinates of the saved source are studs
    isl = []
    for o in bpy.context.scene.objects:
        if o.type != "MESH" or o.name.startswith("COL"):
            continue
        bm = bmesh.new()
        bm.from_mesh(o.data)
        bm.verts.ensure_lookup_table()
        seen = set()
        for v in bm.verts:
            if v.index in seen:
                continue
            stack, comp = [v], []
            seen.add(v.index)
            while stack:
                c = stack.pop()
                comp.append(c)
                for e in c.link_edges:
                    w = e.other_vert(c)
                    if w.index not in seen:
                        seen.add(w.index)
                        stack.append(w)
            pts = [o.matrix_world @ c.co for c in comp]
            lo = [min(p[i] for p in pts) * k for i in range(3)]
            hi = [max(p[i] for p in pts) * k for i in range(3)]
            isl.append((lo, hi, len(comp)))
        bm.free()

    def touch(a, b):
        return all(a[0][i] <= b[1][i] + TOL and b[0][i] <= a[1][i] + TOL for i in range(3))
    grounded = [i for i, b in enumerate(isl) if b[0][2] <= 0.06]
    gs = set(grounded)
    changed = True
    while changed:
        changed = False
        for i, b in enumerate(isl):
            if i not in gs and any(touch(b, isl[g]) for g in gs):
                gs.add(i)
                changed = True
    fl = [isl[i] for i in range(len(isl)) if i not in gs and isl[i][2] > 3]
    print("FLOAT", aid, f"{len(isl)} islands,", f"{len(fl)} floating:", "; ".join(f"z={b[0][2]:.2f}-{b[1][2]:.2f} at ({(b[0][0]+b[1][0])/2:.1f},{(b[0][1]+b[1][1])/2:.1f}) {b[2]}v" for b in fl[:8]))
