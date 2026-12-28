"""RobelioR volcano upload package: GLB export (visual + collision) and German manifest, from the committed .blend.

  mise exec -- blender --background --factory-startup --disable-autoexec \
    --python tools/gen/robelior_package.py -- [--out DIR] [--ids ENV-664,ENV-665,...] \
    [--blend PATH] [--date YYYY-MM-DD] [--commit TEXT] [--copy-to DIR] [--version v1]

Defaults: ids ENV-664..ENV-683 plus ENV-607, ENV-610, ENV-612; --blend assets/source/eldoria-robelior-rock-kit.blend;
--out .local/robelior-volcano-package; --date = today; --commit = short git HEAD of the repo.
The .blend is opened and NEVER saved. Per id it writes <id>-<key>.glb and <id>-<key>-collision.glb plus info.json
and the manifest robelior-volcano-<version>-manifest.md into --out (files in --out are overwritten; use a fresh folder).

--copy-to DIR copies the GLBs as robelior-volcano-<id>-<key>-<version>[-collision].glb and the manifest into DIR.
It aborts BEFORE copying anything if any target name already exists (nothing is ever overwritten). Without it
nothing outside --out is written. Upload to Roblox is a separate step and always needs the owner's yes.
"""
from __future__ import annotations

import argparse
import datetime
import hashlib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path
from types import SimpleNamespace

import bpy

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path.insert(0, str(HERE))
import robelior_rock as R  # noqa: E402

DEFAULT_IDS = ["ENV-%d" % i for i in range(664, 684)] + ["ENV-607", "ENV-610", "ENV-612"]


def parse_args():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    ap = argparse.ArgumentParser(prog="robelior_package")
    ap.add_argument("--out", default=str(REPO / ".local" / "robelior-volcano-package"))
    ap.add_argument("--ids", default=",".join(DEFAULT_IDS))
    ap.add_argument("--blend", default=str(REPO / "assets" / "source" / R.BLEND_NAME))
    ap.add_argument("--date", default=None, help="manifest date, default today")
    ap.add_argument("--commit", default=None, help="source commit text, default short git HEAD")
    ap.add_argument("--copy-to", default=None)
    ap.add_argument("--version", default="v1")
    return ap.parse_args(argv)


def git_head():
    try:
        return subprocess.check_output(["git", "-C", str(REPO), "rev-parse", "--short", "HEAD"], text=True).strip()
    except Exception:
        return "unbekannt"


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def group_proxies(col):
    g = {}
    for c in col:
        base = re.sub(r"-\d+$", "", c["name"].split(" ", 1)[1])
        k = (base, c["kind"], c["hazard"])
        g[k] = g.get(k, 0) + 1
    return g


def export_all(ids, out):
    ent = {e[0]: e for e in R.MODULES}
    info = {}
    for mid in ids:
        e = ent[mid]
        key, name = e[1], e[2]
        root = bpy.data.objects["ROOT | " + name]
        vis = [o for o in root.children if o.type == "MESH"]
        col = [o for o in bpy.data.collections["robelior-rock-kit | collision"].objects if o.get("eldoria_collision_for") == mid]
        assert vis and col, (mid, len(vis), len(col))
        m = SimpleNamespace(id=mid, key=key, name=name)
        R.export_glb(m, root, vis, out / f"{mid}-{key}.glb")
        vb = R._expected_bounds_yup(v.co * R.K for ob in vis for v in ob.data.vertices)
        cr = R.export_collision_glb(m, root, col, out / f"{mid}-{key}-collision.glb", vb)
        tris, neon = 0, []
        for ob in vis:
            ob.data.calc_loop_triangles()
            tris += len(ob.data.loop_triangles)
            if ob.name.endswith("_Neon"):
                neon.append(ob.name)
        info[mid] = {"key": key, "name": name, "tris": tris, "neon": neon, "vis_lo": vb[0], "vis_hi": vb[1],
                     "col": [{"name": c.name, "kind": c["eldoria_collision_fidelity"],
                              "hazard": "lava-" in c.name.split(" ")[-1] or " lava-" in c.name} for c in col],
                     "col_bounds": [cr["bounds_lo"], cr["bounds_hi"]], "root_loc": list(root.location)}
        print("OK", mid, key, tris, [round(a, 2) for a in vb[0]], [round(a, 2) for a in vb[1]])
    (out / "info.json").write_text(json.dumps(info, indent=1), encoding="utf-8")
    return info


def target_names(ids, info, version):
    plan = []
    for mid in ids:
        k = info[mid]["key"]
        plan.append((f"{mid}-{k}.glb", f"robelior-volcano-{mid}-{k}-{version}.glb"))
        plan.append((f"{mid}-{k}-collision.glb", f"robelior-volcano-{mid}-{k}-{version}-collision.glb"))
    return plan


def build_manifest(ids, info, out, version, date, commit):
    plan = target_names(ids, info, version)
    L = [f"# RobelioR Vulkan-Module {version} - Upload-Paket (Manifest)", "",
         f"Erzeugt am {date} aus `assets/source/eldoria-robelior-rock-kit.blend` (Quell-Commit {commit}) mit dem korrigierten Export (Ursprung = Pivot). Nur zum Import in eine Test-Place, nicht veroeffentlicht, nicht hochgeladen, nicht in Studio getestet.", "",
         "## Wichtige Hinweise", "",
         f"- {len(ids)} Module: " + ", ".join(ids) + ".",
         "- ENV-607 (Holzbruecke), ENV-610 (Lavakanal), ENV-612 (Kristallgruppe) stammen aus dem aelteren Kit (wiederverwendet); ENV-664 bis ENV-683 sind neu.",
         "- ENV-673 (lava_turn) wird im ersten Vulkan-Slice nicht benutzt, ist aber im Paket enthalten.",
         "- Orc-Huetten, Turm und Tor, die der Slice benutzt, gehoeren zu einem anderen Team und sind NICHT enthalten.",
         "- Massstab: 1 GLB-Einheit = 1 Stud. Pivot = Mitte der Grundflaeche auf der Unterseite (Y=0), Front = Blender -Y = glTF +Z.",
         "- Meshes mit Suffix `_Neon` muessen in Studio von Hand auf Material Neon gesetzt werden (Emission wird nicht importiert). Farben kommen aus Vertex-Colors (COLOR_0); Materialien sind doubleSided.",
         "- Kollision ist in Studio NICHT automatisch: aus der jeweiligen `-collision.glb` bauen (Box = quaderfoermiger Proxy, Hull = konvexe Huelle; Teile in Studio als anchored, unsichtbar, CanCollide an). Proxies `lava-*` sind Gefahrenvolumen (Schaden), keine Wand.",
         "- Collision-GLB hat denselben Pivot wie das Visual-GLB (beide pivot-relativ, Stud-Masstab).", "",
         "## Module", ""]
    for n, mid in enumerate(ids):
        d = info[mid]
        k = d["key"]
        lo, hi = d["vis_lo"], d["vis_hi"]
        sx, sy, sz = hi[0] - lo[0], hi[1] - lo[1], hi[2] - lo[2]
        L += [f"### {mid} {k} ({d['name']})", "",
              f"- Visual: `{plan[2 * n][1]}`, sha256 `{sha(out / plan[2 * n][0])}`, Dreiecke {d['tris']}",
              f"- Kollision: `{plan[2 * n + 1][1]}`, sha256 `{sha(out / plan[2 * n + 1][0])}`",
              f"- Groesse (Studs, X/Y/Z): {sx:.2f} / {sy:.2f} / {sz:.2f}",
              "- Pivot: Mitte Grundflaeche, Unterseite; Front: Blender -Y (glTF +Z)",
              f"- Neon-Meshes: {', '.join(x.split(' | ')[-1] for x in d['neon']) or 'keine'}",
              "- Kollisionsproxies: " + "; ".join(f"{b} x{c} ({kd}{', Gefahr' if hz else ''})"
                                                 for (b, kd, hz), c in group_proxies(d["col"]).items()), ""]
    L += ["## Quellen/Grenzen", "",
          "- Quellskript: tools/gen/robelior_package.py mit tools/gen/robelior_rock.py. Renders lokal, nicht Teil des Pakets.",
          "- Nicht geprueft: Import in Studio, Pivot/Front in Studio, Kollision in Roblox, Neon-Aussehen."]
    man = out / f"robelior-volcano-{version}-manifest.md"
    man.write_text("\n".join(L) + "\n", encoding="utf-8")
    return man, plan


def main():
    a = parse_args()
    ids = [s.strip() for s in a.ids.split(",") if s.strip()]
    out = Path(a.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    dest = Path(a.copy_to).resolve() if a.copy_to else None
    bpy.ops.wm.open_mainfile(filepath=str(Path(a.blend).resolve()))  # never saved
    info = export_all(ids, out)
    date = a.date or datetime.date.today().isoformat()
    commit = a.commit or git_head()
    man, plan = build_manifest(ids, info, out, a.version, date, commit)
    print("package written:", out, len(plan), "GLBs +", man.name)
    if dest:
        man_t = dest / man.name
        targets = [dest / t for _s, t in plan] + [man_t]
        clash = [str(t) for t in targets if t.exists()]
        if clash:
            raise SystemExit("ABORT, nothing copied; targets exist: " + ", ".join(clash))
        dest.mkdir(parents=True, exist_ok=True)
        for (s, t) in plan:
            shutil.copyfile(out / s, dest / t)
        shutil.copyfile(man, man_t)
        for (s, t) in plan:
            assert sha(out / s) == sha(dest / t), t
        print("copied", len(plan), "files + manifest to", dest)


main()
