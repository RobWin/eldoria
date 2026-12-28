"""Download a CC0 animation pack into the git-ignored cache and record where it came from.

Run:  py -I tools/anim/fetch.py [SOURCE] [--cache DIR] [--archive FILE] [--url URL]
SOURCE is a key of SOURCES below (default kaykit). Both packs are free "name your price" itch.io downloads: no login,
no payment. The archive is untrusted data: the downloaded bytes must match the expected size and sha256 of the
sources table (a mismatch is refused, nothing is extracted), it is extracted to an empty directory with path checks,
nothing from it is executed, and the licence text found INSIDE the archive (the expected licence file of that source)
must say CC0 (licence_gate.py) before the record is marked redistributable. A different pack version means a reviewed
change of the table, not a silent accept. Output: <cache>/<source>/source.json plus <cache>/<source>/extracted/.
"""
import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import urllib.parse
import urllib.request
import zipfile
from http.cookiejar import CookieJar

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import licence_gate  # noqa: E402

MAX_BYTES = 200 * 1024 * 1024
UA = "eldoria-anim-fetch/1"

# One row per source. `archiveName` is the expected upload name (chosen by name if the page lists several uploads; for a
# local --archive the file name is not compared, size and sha256 are). `licenceFile` is the expected licence inside.
SOURCES = {
    "kaykit": {
        "name": "KayKit Character Animations 1.1",
        "author": "Kay Lousberg",
        "page": "https://kaylousberg.itch.io/kaykit-character-animations",
        "fallback": "https://opengameart.org/ (search: KayKit Character Animations; same CC0 pack, not scripted)",
        "sourceVersion": "Free 1.1",
        "archiveName": "KayKit_Character_Animations_1.1.zip",
        "sizeBytes": 14858957,
        "sha256": "65882f31f905ad2e953819648a59287cdeab8f623908d5ef701971d3758be20f",
        "licenceFile": "KayKit_Character_Animations_1.1/License.txt",
        "archiveRoot": "KayKit_Character_Animations_1.1",
        "noticeAnchor": "THIRD-PARTY-NOTICES.md#kaykit-character-animations",
    },
    "quaternius-ual1": {
        "name": "Universal Animation Library [Standard]",
        "author": "Quaternius",
        "page": "https://quaternius.itch.io/universal-animation-library",
        "fallback": "https://quaternius.com/ (same free Standard pack, not scripted)",
        "sourceVersion": "Standard (free)",
        "archiveName": "Universal Animation Library[Standard].zip",
        "sizeBytes": 15904933,
        "sha256": "cc73fc4e495b82958207316596317a3f40b9fa38065bde1027937452da537724",
        "licenceFile": "Universal Animation Library[Standard]/License.txt",
        "archiveRoot": "Universal Animation Library[Standard]",
        "noticeAnchor": "THIRD-PARTY-NOTICES.md#quaternius-universal-animation-library-standard",
    },
    "quaternius-ual2": {
        "name": "Universal Animation Library 2 [Standard]",
        "author": "Quaternius",
        "page": "https://quaternius.itch.io/universal-animation-library-2",
        "fallback": "https://quaternius.com/ (same free Standard pack, not scripted)",
        "sourceVersion": "Standard (free)",
        "archiveName": "Universal Animation Library 2[Standard].zip",
        "sizeBytes": 18735003,
        "sha256": "4008ea208a604773a2b2177d965f0f5d3195498b5bf838c3f5785d68e95f2a68",
        "licenceFile": "Universal Animation Library 2[Standard]/License.txt",
        "archiveRoot": "Universal Animation Library 2[Standard]",
        "noticeAnchor": "THIRD-PARTY-NOTICES.md#quaternius-universal-animation-library-2-standard",
    },
}


def verify_blob(spec, blob):
    """Check downloaded bytes against the table. Returns (ok, reason). Pure."""
    if len(blob) != spec["sizeBytes"]:
        return False, "size %d differs from the expected %d" % (len(blob), spec["sizeBytes"])
    digest = hashlib.sha256(blob).hexdigest()
    if digest != spec["sha256"]:
        return False, "sha256 %s differs from the expected %s" % (digest, spec["sha256"])
    return True, "size and sha256 match"


def pick_upload(uploads, expected):
    """uploads: [(id, name)]. One upload is taken as is (verify_blob still decides); several are chosen by the
    expected name and refused when none or more than one matches. Returns (id, name). Pure."""
    if not uploads:
        raise RuntimeError("no free upload found on the page")
    if len(uploads) == 1:
        return uploads[0]
    named = [u for u in uploads if u[1] == expected]
    if len(named) != 1:
        raise RuntimeError("%d uploads, %d named %r - refusing to guess" % (len(uploads), len(named), expected))
    return named[0]


def _opener():
    return urllib.request.build_opener(urllib.request.HTTPCookieProcessor(CookieJar()))


def _get(op, url, data=None, limit=MAX_BYTES):
    req = urllib.request.Request(url, data=data, headers={"User-Agent": UA})
    with op.open(req, timeout=60) as resp:
        body = resp.read(limit + 1)
        if len(body) > limit:
            raise RuntimeError("response too large: " + url)
        return body, resp.headers


def _csrf(html):
    m = re.search(r'name="csrf_token" value="([^"]+)"', html)
    if not m:
        raise RuntimeError("no csrf token on page")
    return m.group(1)


def parse_uploads(html):
    """[(upload id, name)] from the itch.io download page."""
    out = []
    for chunk in html.split('data-upload_id="')[1:]:
        uid = re.match(r"(\d+)", chunk)
        name = re.search(r'class="name" title="([^"]+)"', chunk)
        if uid:
            out.append((uid.group(1), name.group(1) if name else ""))
    return out


def download_itch(page, expected_name):
    """Free download flow of an itch.io page (name your price, no login). Returns (bytes, filename, version, url)."""
    op = _opener()
    html = _get(op, page + "/purchase")[0].decode("utf8", "replace")
    token = urllib.parse.urlencode({"csrf_token": _csrf(html)}).encode()
    dl_page = json.loads(_get(op, page + "/download_url", token)[0])["url"]
    html = _get(op, dl_page)[0].decode("utf8", "replace")
    upload_id, version = pick_upload(parse_uploads(html), expected_name)
    token = urllib.parse.urlencode({"csrf_token": _csrf(html)}).encode()
    meta = json.loads(_get(op, "%s/file/%s?source=game_download" % (page, upload_id), token)[0])
    blob, headers = _get(op, meta["url"])
    disp = headers.get("Content-Disposition", "")
    fn = re.search(r'filename\*?=(?:UTF-8\'\')?"?([^";]+)', disp)
    filename = os.path.basename(urllib.parse.unquote(fn.group(1))) if fn else expected_name
    return blob, filename, version or "unknown", page


def safe_extract(zip_path, dest):
    """Extract into an EMPTY dir; refuse absolute paths, .. and symlinks. Never executes anything."""
    if os.path.isdir(dest) and os.listdir(dest):
        raise RuntimeError("extraction dir not empty: " + dest)
    os.makedirs(dest, exist_ok=True)
    root = os.path.realpath(dest)
    with zipfile.ZipFile(zip_path) as zf:
        for info in zf.infolist():
            target = os.path.realpath(os.path.join(dest, info.filename))
            if not (target == root or target.startswith(root + os.sep)):
                raise RuntimeError("unsafe path in archive: " + info.filename)
            if (info.external_attr >> 16) & 0o170000 == 0o120000:
                raise RuntimeError("symlink in archive: " + info.filename)
        zf.extractall(dest)


def read_licences(dest):
    out = {}
    names = []
    for base, _dirs, files in os.walk(dest):
        for f in files:
            names.append(os.path.relpath(os.path.join(base, f), dest).replace("\\", "/"))
    for n in licence_gate.licence_files(names):
        with open(os.path.join(dest, n), "rb") as fh:
            out[n] = fh.read(200000).decode("utf8", "replace")
    return out, names


def licence_for(spec, texts):
    """Licence gate on the expected licence file of the source only. Returns (ok, reason, chosen). Pure."""
    expected = spec["licenceFile"]
    if expected not in texts:
        return False, "expected licence file %r not found inside the archive" % expected, None
    ok, reason, chosen = licence_gate.gate_archive(texts)
    if ok and chosen != expected:
        return False, "CC0 statement is in %r, not in the expected %r" % (chosen, expected), None
    return ok, reason, chosen


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("source", nargs="?", default="kaykit", choices=sorted(SOURCES))
    ap.add_argument("--cache", default=os.path.join(os.getcwd(), ".cache", "anim"))
    ap.add_argument("--url", help="override the page (the downloaded bytes still must match the table)")
    ap.add_argument("--archive", help="use an already downloaded archive instead of downloading")
    args = ap.parse_args(argv)
    spec = SOURCES[args.source]
    root = os.path.join(args.cache, args.source)
    os.makedirs(root, exist_ok=True)
    page = args.url or spec["page"]
    if args.archive:
        with open(args.archive, "rb") as fh:
            blob = fh.read()
        filename, version, url = spec["archiveName"], spec["sourceVersion"], page
    else:
        blob, filename, version, url = download_itch(page, spec["archiveName"])
        version = spec["sourceVersion"]
    ok, why = verify_blob(spec, blob)
    if not ok:
        print("ARCHIVE REFUSED: " + why + " - nothing was written or extracted", file=sys.stderr)
        return 3
    archive = os.path.join(root, "archive-" + hashlib.sha256(blob).hexdigest()[:12] + ".zip")
    with open(archive, "wb") as fh:
        fh.write(blob)
    extracted = os.path.join(root, "extracted")
    if os.path.isdir(extracted):
        shutil.rmtree(extracted)
    safe_extract(archive, extracted)
    texts, names = read_licences(extracted)
    ok, reason, chosen = licence_for(spec, texts)
    record = {
        "source": args.source,
        "sourceName": spec["name"],
        "sourceUrl": url,
        "fallbackUrl": spec["fallback"],
        "author": spec["author"],
        "sourceVersion": version,
        "archiveName": filename,
        "sizeBytes": len(blob),
        "sha256": hashlib.sha256(blob).hexdigest(),
        "archiveFileCount": len(names),
        "archiveRoot": spec["archiveRoot"],
        "noticeAnchor": spec["noticeAnchor"],
        "licenceFile": chosen,
        "licenceText": texts.get(chosen) if chosen else None,
        "licenceGate": {"passed": ok, "reason": reason},
        "redistributable": ok,
        "archivePath": archive,
        "extractedPath": extracted,
    }
    with open(os.path.join(root, "source.json"), "w", encoding="utf8") as fh:
        json.dump(record, fh, indent=2)
    print(json.dumps({k: v for k, v in record.items() if k != "licenceText"}, indent=2))
    if not ok:
        print("LICENCE GATE FAILED: " + reason + " - nothing may be committed from this source", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
