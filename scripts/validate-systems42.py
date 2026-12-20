#!/usr/bin/env python3
"""Validate the Eldoria wiki links, IDs and issue-plan traceability."""
from pathlib import Path
import re
import sys
import yaml

ROOT = Path(__file__).resolve().parents[1]
SPEC = ROOT / "sys42/spec"
errors = []
pages = {}
stems = set()
for folder in ("wiki", "archive/sources"):
    for p in sorted((SPEC / folder).rglob("*.md")):
        m = re.match(r"\A---\r?\n(.*?)\r?\n---\r?\n", p.read_text(encoding="utf-8"), re.S)
        if not m:
            errors.append(f"{p}: missing frontmatter")
            continue
        data = yaml.safe_load(m.group(1))
        pid = data.get("id")
        if not isinstance(pid, str) or not re.fullmatch(r"[A-Z]+-\d{3,}", pid):
            errors.append(f"{p}: invalid ID {pid!r}")
            continue
        if pid in pages or p.stem in stems:
            errors.append(f"{p}: duplicate ID/stem {pid}")
        if not p.stem.startswith(pid + "-"):
            errors.append(f"{p}: filename must start with ID")
        pages[pid] = p
        stems.add(p.stem)
for p in [*pages.values(), SPEC / "index.md"]:
    for target in re.findall(r"\[\[([^\]|#]+)(?:[#|][^\]]*)?\]\]", p.read_text(encoding="utf-8")):
        if target not in stems:
            errors.append(f"{p.relative_to(ROOT)}: missing wiki target {target}")

trace = (ROOT / "docs/REQUIREMENTS-TRACEABILITY.md").read_text(encoding="utf-8")
rows = re.findall(r"^\| \[#(\d+)\]\([^)]+\) \| (FR-\d+) \| .*?\[Checklist\]\(([^)]+)\) \|$", trace, re.M)
seen = set()
for num, pid, plan in rows:
    n = int(num)
    if n in seen:
        errors.append(f"Duplicate trace row for #{n}")
    seen.add(n)
    if pid not in pages:
        errors.append(f"#{n}: missing {pid}")
        continue
    body = pages[pid].read_text(encoding="utf-8")
    if not re.fullmatch(rf"https://github\.com/RobWin/eldoria/issues/{n}#issuecomment-\d+", plan):
        errors.append(f"#{n}: invalid implementation-plan URL")
    if plan not in body or f"https://github.com/RobWin/eldoria/issues/{n}" not in body:
        errors.append(f"#{n}: page does not link issue and plan")
missing = (set(range(1, 22)) | set(range(24, 41))) - seen
if missing:
    errors.append(f"Missing original backlog trace rows: {sorted(missing)}")
for prefix, count in (("FR", 55), ("QR", 25), ("GOAL", 18), ("DT", 12), ("BB", 42), ("EIF", 7), ("CTX", 1), ("DR", 13)):
    for n in range(1, count + 1):
        if f"{prefix}-{n:03}" not in pages:
            errors.append(f"Missing original requirement {prefix}-{n:03}")
# Ensure canonical ADRs and their typed projections do not silently diverge.
for n in range(4, 16):
    pid = f"DR-{n-2:03}"
    canonical = list((ROOT / "docs/adr").glob(f"{n:04}-*.md"))
    if len(canonical) != 1 or pid not in pages:
        errors.append(f"Missing/ambiguous ADR mapping {n:04} -> {pid}")
        continue
    text = pages[pid].read_text(encoding="utf-8")
    body = text.split("---", 2)[2].strip()
    expected = canonical[0].read_text(encoding="utf-8").strip()
    if not body.startswith(expected + "\n\n[Canonical ADR]("):
        errors.append(f"ADR {n:04} and {pid} differ; update both in one change")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print(f"Systems42: {len(pages)} typed pages, {len(rows)} linked issue plans validated.")
