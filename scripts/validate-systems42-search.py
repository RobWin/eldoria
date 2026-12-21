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

# The upstream dashboard harness uses the exact browser ranking implementation.
# A domain term is a relevant result, as are the specified related requirements.
if len(sys.argv) > 2:
    import subprocess

    queries = [
        ("FR-041", {"FR-041"}),
        ("FR-050", {"FR-050"}),
        ("QR-018", {"QR-018"}),
        ("GOAL-015", {"GOAL-015"}),
        ("inventory tetris", {"DT-001", "FR-016", "FR-041", "FR-042"}),
        ("Ausrüstung", {"DT-002", "FR-019", "FR-044", "FR-045"}),
        ("auction house", {"DT-008", "FR-009", "FR-051"}),
        ("Zauberbuch", {"DT-007", "FR-022", "FR-047"}),
        ("quickbar", {"DT-011", "FR-021", "FR-046"}),
        ("Lagertruhe", {"DT-005", "FR-004", "FR-036"}),
    ]
    passed = 0
    for query, relevant in queries:
        result = subprocess.run(
            ["node", sys.argv[2], query],
            input=json.dumps(index),
            text=True,
            capture_output=True,
            check=True,
        )
        top = [hit["id"] for hit in json.loads(result.stdout)[:5]]
        matched = bool(relevant.intersection(top))
        passed += int(matched)
        print(f"{'PASS' if matched else 'FAIL'} {query}: {top}")
    assert passed >= 9, f"Search relevance: {passed}/10, expected >=9/10"
    print(f"Native dashboard search relevance: {passed}/10 queries passed.")

# Verify the published architecture includes both existing and target blocks.
for ident in ("BB-001", "BB-020", "BB-022", "BB-024", "BB-030", "BB-035", "EIF-002", "EIF-007", "CTX-001"):
    assert ident in by_id, f"Missing architecture search record {ident}"
assert "current-architecture" in by_id["BB-022"]["fields"]["tags"]
assert "target-architecture" in by_id["BB-035"]["fields"]["tags"]
print("Architecture and dependency search records verified.")

for ident in ("DR-002", "DR-013", "BB-038", "BB-039", "BB-042", "QR-022", "QR-025"):
    assert ident in by_id, f"Missing game architecture record: {ident}"
print("Game architecture decision and target block search records verified.")

for ident in ("BB-044", "BB-045", "BB-049", "BB-055", "BB-056", "BB-057", "DR-014", "DR-015", "DR-016"):
    assert ident in by_id, f"Missing current adoption record: {ident}"
print("Current SurvivorCore architecture records verified.")
