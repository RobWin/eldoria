#!/usr/bin/env python3
"""Materialize the pinned official Systems42 kit without replacing project content."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = "https://github.com/systems42-org/systems42.git"
REVISION = "1a4c968195a3f27a22c06dd4c98aee3926ea5b98"

def run(*args, cwd=None):
    subprocess.run(args, cwd=cwd, check=True)

def main():
    if sys.version_info < (3, 12):
        raise SystemExit("Systems42 requires Python 3.12 or newer.")
    with tempfile.TemporaryDirectory(prefix="eldoria-sys42-") as tmp:
        base = Path(tmp)
        upstream, staging = base / "upstream", base / "installed"
        upstream.mkdir()
        run("git", "init", "-q", cwd=upstream)
        run("git", "fetch", "--depth=1", UPSTREAM, REVISION, cwd=upstream)
        run("git", "checkout", "--detach", "FETCH_HEAD", cwd=upstream)
        sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=upstream, text=True).strip()
        if sha != REVISION:
            raise SystemExit("Unexpected upstream revision")
        run(sys.executable, str(upstream / "sys42/method/scripts/install.py"),
            "install", "--source", str(upstream), "--target", str(staging), "--init")
        paths = []
        for rel in ("sys42/method", "sys42/dashboard.sh", "sys42/.obsidian",
                    ".agents/skills", ".claude/skills", "sys42/custom"):
            src = staging / rel
            if src.is_file():
                paths.append(src)
            elif src.is_dir():
                paths.extend(p for p in src.rglob("*") if p.is_file())
        changes = []
        for src in paths:
            dst = ROOT / src.relative_to(staging)
            if dst.is_symlink() or any(p.is_symlink() for p in dst.parents if p != ROOT):
                raise SystemExit(f"Refusing linked destination: {dst}")
            if dst.exists():
                if not dst.is_file() or dst.read_bytes() != src.read_bytes():
                    raise SystemExit(f"Setup conflict (no files copied): {dst.relative_to(ROOT)}")
            else:
                changes.append((src, dst))
        created = []
        try:
            for src, dst in changes:
                dst.parent.mkdir(parents=True, exist_ok=True)
                with dst.open("xb") as out:
                    created.append(dst)
                    out.write(src.read_bytes())
                shutil.copymode(src, dst)
        except Exception:
            for p in reversed(created):
                p.unlink(missing_ok=True)
            raise
    print(f"Systems42 method ready ({REVISION}). Project spec and Roblox source unchanged.")

if __name__ == "__main__":
    main()
