// deps_root of the enemy generators: the working tree counts only when ALL pinned blobs match there. Runs plain Python, no Blender.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import test from "node:test";
import { fileURLToPath } from "node:url";

const path = (name) => fileURLToPath(new URL(`../tools/gen/characters/${name}`, import.meta.url));
const PYTHON = process.platform === "win32" ? "py" : "python3";

const CHECK = `
import importlib.util, sys, tempfile
from pathlib import Path
sys.dont_write_bytecode = True
spec = importlib.util.spec_from_file_location("enemy_common", sys.argv[1])
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    (root / "a.py").write_bytes(b"a\\n")
    (root / "b.py").write_bytes(b"b\\n")
    m.REPO = root
    m.EXPECTED_BLOBS = {n: m.blob_sha1(root / n) for n in ("a.py", "b.py")}
    assert m.deps_root([]) == root
    assert m.deps_root(["--deps", tmp]) == root.resolve()
    (root / "b.py").write_bytes(b"changed\\n")
    assert m.deps_root([]) == m.DEPS_DEFAULT
    (root / "b.py").unlink()
    assert m.deps_root([]) == m.DEPS_DEFAULT
`;

test("deps_root takes the working tree only if all pinned blobs match", () => {
  execFileSync(PYTHON, ["-I", "-c", CHECK, path("enemy_common.py")], { stdio: "pipe" });
});

test("the orc generator has the same deps_root", () => {
  const body = (name) => readFileSync(path(name), "utf8").replace(/\r\n/g, "\n").match(/def deps_root\(argv\):\n(?: {4}.*\n)+/)[0];
  assert.equal(body("enemy_orc_warrior.py"), body("enemy_common.py"));
});
