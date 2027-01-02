"""Run Sword A sequence checks against an authorized, versioned Roblox test place."""
import argparse
import json
import os
from pathlib import Path
import re
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[2]
API = "https://apis.roblox.com/cloud/v2/"
KEY_ENV = "ELDORIA_ROBLOX_TEST_API_KEY"


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def make_script(clip_file, universe, place, version):
    def inline(name, source):
        return f"local {name} = (function()\n{source}\nend)()\n"

    return (
        f'assert(game.GameId == {universe} and game.PlaceId == {place}, "Wrong test place")\n'
        f'assert(game.PlaceVersion == {version}, "Wrong test place version")\n'
        'local storage = game:GetService("ReplicatedStorage")\n'
        'assert(storage:FindFirstChild("Eldoria"), "Test place needs the Eldoria modules")\n'
        + inline("builder", (ROOT / "tools/studio/melee-pose-builder.luau").read_text(encoding="utf-8"))
        + inline("review", (ROOT / "tools/studio/ual2-sword-review.luau").read_text(encoding="utf-8"))
        + inline("clip", clip_file.read_text(encoding="utf-8"))
        + """
local sequence, markers = review.build(builder, clip)
local frames = sequence:GetKeyframes()
assert(#frames == 85, "Expected 85 Sword A keyframes")
sequence:Destroy()
return { check = "eldoria-sword-a-sequence", frames = #frames, markers = markers }
"""
    )


def run_task(script, target, key):
    opener = build_opener(NoRedirect())

    def call(path, body=None):
        data = json.dumps(body).encode("utf-8") if body is not None else None
        request = Request(API + path, data=data, headers={"x-api-key": key, "Content-Type": "application/json"})
        with opener.open(request, timeout=30) as response:
            return json.load(response)

    task = call(target + "/luau-execution-session-tasks", {"script": script})
    path = task["path"]
    pattern = re.escape(target) + r"/luau-execution-sessions/[A-Za-z0-9_-]+/tasks/[A-Za-z0-9_-]+"
    if not re.fullmatch(pattern, path):
        raise ValueError("Unexpected task path returned by Roblox")
    print(f"Roblox task {path}", file=sys.stderr, flush=True)
    deadline = time.monotonic() + 330
    while task.get("state") in (None, "STATE_UNSPECIFIED", "QUEUED", "PROCESSING"):
        if time.monotonic() >= deadline:
            raise TimeoutError("Timed out waiting for the Roblox task")
        time.sleep(3)
        task = call(path)

    if task["state"] != "COMPLETE":
        raise RuntimeError(f"Roblox task {task['state']}: {task.get('error', {})}")
    results = task["output"]["results"]
    if not isinstance(results, list) or len(results) != 1:
        raise ValueError("Expected one Sword A result")
    result = results[0]
    if not isinstance(result, dict) or result.get("check") != "eldoria-sword-a-sequence" or result.get("frames") != 85:
        raise ValueError("Expected Sword A sequence evidence")
    if len(result.get("markers", {})) != 11:
        raise ValueError("Expected eleven Sword A markers")
    return result


def positive_id(value):
    if not re.fullmatch(r"[1-9][0-9]*", value) or int(value) >= 2**53:
        raise argparse.ArgumentTypeError("expected a positive Roblox ID or version")
    return int(value)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--universe", type=positive_id, required=True, help="separate private test experience")
    parser.add_argument("--place", type=positive_id, required=True)
    parser.add_argument("--version", type=positive_id, required=True)
    parser.add_argument("--clip", type=Path, required=True, help="generated UAL2SwordRegularAProof.luau")
    parser.add_argument("--emit-script", action="store_true", help="print the task without contacting Roblox")
    args = parser.parse_args()
    try:
        script = make_script(args.clip, args.universe, args.place, args.version)
        if args.emit_script:
            print(script, end="")
            return 0
        key = os.environ.get(KEY_ENV)
        if not key:
            parser.error(f"Set {KEY_ENV} in the runner's secret environment")
        target = f"universes/{args.universe}/places/{args.place}/versions/{args.version}"
        print(json.dumps(run_task(script, target, key), indent=2))
    except HTTPError as exc:
        print(f"Roblox Open Cloud returned HTTP {exc.code}", file=sys.stderr)
        return 1
    except (OSError, URLError, ValueError, RuntimeError, KeyError) as exc:
        print(f"Sword A check failed: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
