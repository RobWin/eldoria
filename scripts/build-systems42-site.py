#!/usr/bin/env python3
"""Export the official Systems42 static dashboard to a Pages subpath."""
from pathlib import Path
import argparse
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
DASHBOARD_REV = "018ba68a77ca1e8932b60aa34a1b1ce798002839"

def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--dashboard", type=Path, required=True)
    p.add_argument("--out", type=Path, required=True)
    p.add_argument("--prefix", default="/eldoria")
    a = p.parse_args()
    dashboard = a.dashboard.resolve()
    out = a.out.resolve()
    prefix = a.prefix.rstrip("/")
    if prefix and not re.fullmatch(r"/[A-Za-z0-9._/-]+", prefix):
        p.error("prefix must be a URL path")
    rev = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=dashboard, text=True).strip()
    if rev != DASHBOARD_REV:
        p.error("dashboard checkout does not match the reviewed pin")
    if out.exists():
        p.error("output already exists; choose an empty new output path")
    with tempfile.TemporaryDirectory(prefix="eldoria-pages-") as tmp:
        temp = Path(tmp)
        subprocess.run([sys.executable, str(dashboard / "site/build.py"),
                        "--repo", str(dashboard), "--demo-wiki", str(ROOT),
                        "--out", str(temp), "--export-only", "demo",
                        "--fail-on-version-mismatch"], check=True)
        demo = temp / "demo"
        if not (demo / "index.html").is_file() or not (demo / "search.json").is_file():
            raise SystemExit("Upstream export did not create its dashboard and search index")
        for f in demo.rglob("*"):
            if f.suffix not in {".html", ".js", ".css", ".json", ".svg"} or not f.is_file():
                continue
            s = f.read_text(encoding="utf-8")
            s = re.sub(r"""(["'])/demo(?=/|["'])""", lambda m: m[1] + prefix + ("/" if not prefix and m.string[m.end():m.end()+1] != "/" else ""), s)
            s = s.replace('href="/"', f'href="{prefix}/"')
            s = re.sub(r'href="/(docs|downloads)/"', r'href="https://dashboard.systems42.org/\1/"', s)
            s = s.replace("url=/demo/", f"url={prefix}/")
            if re.search(r"""["']/demo(?:/|["'])""", s):
                raise SystemExit(f"Unrewritten dashboard path in {f.relative_to(demo)}")
            f.write_text(s, encoding="utf-8")
        shutil.copytree(demo, out)
        (out / ".nojekyll").touch()
    print(f"Static Systems42 dashboard exported to {out}")

if __name__ == "__main__":
    main()
