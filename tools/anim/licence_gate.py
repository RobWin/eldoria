"""Licence gate for third-party animation sources (pure Python, no third-party imports).

Only an archive whose OWN licence text says CC0 may produce committed files. The text found inside the archive is
what counts, not the web page of the store.
"""
import re

_CC0_MARKERS = (
    re.compile(r"\bCC0\b", re.I),
    re.compile(r"creative\s+commons\s+zero", re.I),
    re.compile(r"creativecommons\.org/publicdomain/zero", re.I),
)
# Anything that narrows or replaces a CC0 grant makes the archive fail the gate.
_BLOCKERS = (
    re.compile(r"\bCC[\s-]*BY\b", re.I),
    re.compile(r"attribution[\s-]*(required|noncommercial)", re.I),
    re.compile(r"non[\s-]?commercial", re.I),
    re.compile(r"no[\s-]?derivatives?", re.I),
    re.compile(r"all\s+rights\s+reserved", re.I),
    re.compile(r"personal\s+use\s+only", re.I),
)
LICENCE_FILE = re.compile(r"(^|/)(licen[cs]e|copying|readme)[^/]*\.(txt|md|rst)$|(^|/)licen[cs]e[^/]*$", re.I)


def licence_files(names):
    """Names inside an archive that look like licence texts (licence files first, readmes after)."""
    hits = [n for n in names if LICENCE_FILE.search(n.replace("\\", "/"))]
    return sorted(hits, key=lambda n: (0 if re.search(r"licen[cs]e|copying", n, re.I) else 1, n))


def check_licence_text(text):
    """Return (ok, reason). ok only for a text that states CC0 and has no narrowing term."""
    if not isinstance(text, str) or not text.strip():
        return False, "empty licence text"
    for blocker in _BLOCKERS:
        found = blocker.search(text)
        if found:
            return False, "narrowing term: " + found.group(0)
    if not any(m.search(text) for m in _CC0_MARKERS):
        return False, "no CC0 statement"
    return True, "CC0"


def gate_archive(files):
    """files: {archive path: text} of the licence candidates found inside the archive.

    Passes when at least one real licence file (not a readme) states CC0 and no candidate contradicts it."""
    if not files:
        return False, "no licence file inside the archive", None
    chosen = None
    for name in licence_files(files):
        ok, reason = check_licence_text(files[name])
        if not ok:
            if reason.startswith("narrowing"):
                return False, name + ": " + reason, None
            continue
        if chosen is None and re.search(r"licen[cs]e|copying", name, re.I):
            chosen = name
    if chosen is None:
        return False, "no licence file states CC0", None
    return True, "CC0", chosen
