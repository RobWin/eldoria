"""Compare the collision sentence of the RobelioR cone path module sidecars (assets/catalog/models/ENV-626..663.json) with
assets/specs/robelior-rock-kit.json (the spec's collision.note is generated from the real proxy names).

  py -I tools/gen/robelior_sidecar_sync.py          check only, exit 1 on any difference
  py -I tools/gen/robelior_sidecar_sync.py --write  rewrite the 'Collision: ...' sentence in the sidecar notes

Pure Python (no Blender). Only the collision sentence of notes is touched; every other sidecar field stays as it is."""
import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SPEC = REPO / "assets/specs/robelior-rock-kit.json"
SIDE = REPO / "assets/catalog/models"
PAT = re.compile(r"Collision: .*?, in the \.blend\. ")


def wanted(asset):
    note = asset["collision"]["note"]
    summary = note.split("proxies: ", 1)[1].split("; proxies named lava-*", 1)[0]
    return f"Collision: {summary}; lava-* are hazard volumes, in the .blend. "


def main():
    write = "--write" in sys.argv[1:]
    spec = json.loads(SPEC.read_text(encoding="utf-8"))
    bad = []
    for a in spec["assets"]:
        num = int(a["id"].split("-")[1])
        f = SIDE / f"{a['id']}.json"
        if num < 626 or not f.exists():
            continue
        sc = json.loads(f.read_text(encoding="utf-8"))
        notes = sc.get("notes", "")
        if not PAT.search(notes):
            continue
        new = PAT.sub(lambda _m: wanted(a), notes, count=1)
        if new != notes:
            bad.append(a["id"])
            if write:
                sc["notes"] = new
                f.write_text(json.dumps(sc, indent=2) + "\n", encoding="utf-8")
    print(("rewritten" if write else "differs from the spec"), len(bad), bad)
    return 1 if bad and not write else 0


if __name__ == "__main__":
    raise SystemExit(main())
