#!/usr/bin/env python3
"""Check the actual generated/published Systems42 search index."""
import json
import sys
from pathlib import Path

index = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
records = index["records"]
by_id = {r["id"]: r for r in records}
assert len(by_id) == len(records), "Duplicate search record ID"
expected = {
    "FR-041": "inventory",
    "FR-044": "equipment",
    "FR-030": "combat",
    "FR-033": "extraction",
    "FR-050": "trading",
    "FR-035": "persistence",
    "FR-052": "monetization",
    "FR-055": "documentation",
}
for ident, tag in expected.items():
    record = by_id[ident]
    assert tag in record["fields"]["tags"], (ident, tag)
    assert record["url"] and record["title"], ident
for ident in ("GOAL-018", "QR-021", "DT-012"):
    assert ident in by_id, f"Missing {ident}"
groups = [set(group) for group in index["synonyms"]]
for a, b in (("spatial inventory", "inventory tetris"),
             ("equipment", "ausrüstung"),
             ("marketplace", "auction house"),
             ("spell loadout", "zauberbuch"),
             ("hotbar", "quickbar")):
    assert any({a, b} <= group for group in groups), (a, b)
print(f"Verified {len(records)} search records, topic tags and synonym groups.")
