#!/usr/bin/env python3
"""Proves check-provenance's download retry without the network (#96): GitHub's 5xx, dropped connections and timeouts
are tried again for a minute; a 4xx fails at once.

    python3 -I scripts/test-check-provenance.py
"""
import importlib.util
import copy
import io
import json
import os
import sys
import urllib.error

here = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location("check_provenance", os.path.join(here, "check-provenance.py"))
cp = importlib.util.module_from_spec(spec)
spec.loader.exec_module(cp)


class Answer:
    def __init__(self, body: bytes): self.body = body
    def __enter__(self): return self
    def __exit__(self, *a): return False
    def read(self): return self.body


def scripted(*outcomes):
    """A urlopen that answers each call with the next outcome: an exception is raised, bytes are returned."""
    calls = []
    def urlopen(req, timeout):
        calls.append(req.full_url)
        outcome = outcomes[len(calls) - 1]
        if isinstance(outcome, Exception):
            raise outcome
        return Answer(outcome)
    return urlopen, calls


def http(code): return urllib.error.HTTPError("https://example.invalid/u", code, "x", {}, io.BytesIO())


failures = 0
def check(name, ok):
    global failures
    print(("ok    " if ok else "FAIL  ") + name)
    failures += 0 if ok else 1


waits = []
cp.time.sleep = waits.append

check("a tree file pinned at its own tag uses it", cp.tree_tag({"coreTag": "v0.13.0", "from": "x", "sha256": "y"}, "v0.9.0") == "v0.13.0")
check("a tree file without one uses the section's tag", cp.tree_tag({"from": "x", "sha256": "y"}, "v0.9.0") == "v0.9.0")

cp.urllib.request.urlopen, calls = scripted(http(504), b"data")
check("a 504 then an answer returns the answer", cp.fetch("https://example.invalid/u") == b"data" and len(calls) == 2)

cp.urllib.request.urlopen, calls = scripted(urllib.error.URLError("reset"), TimeoutError(), b"data")
check("a dropped connection and a timeout are tried again", cp.fetch("https://example.invalid/u") == b"data" and len(calls) == 3)

waits.clear()
cp.urllib.request.urlopen, calls = scripted(*[http(503)] * 6)
try:
    cp.fetch("https://example.invalid/u"); check("a minute of 5xx fails", False)
except urllib.error.HTTPError as e:
    check("a minute of 5xx fails, and reads as GitHub's side", sum(waits) == 62 and len(calls) == 6 and cp.unreachable(e))

cp.urllib.request.urlopen, calls = scripted(http(404), b"never")
try:
    cp.fetch("https://example.invalid/u"); check("a 404 fails", False)
except urllib.error.HTTPError as e:
    check("a 404 fails at once, and reads as a missing file", len(calls) == 1 and not cp.unreachable(e))

cp.urllib.request.urlopen, calls = scripted(*[http(504)] * 6, b"from the link")
body = cp.release_asset("v9", "a.json", {"a.json": "https://api.github.com/repos/o/r/releases/assets/1"})
check("an asset whose API endpoint keeps failing comes from the download link",
      body == b"from the link" and calls[0].startswith("https://api.github.com/") and calls[-1].endswith("/v9/a.json"))

cp.urllib.request.urlopen, calls = scripted(b"from the api")
check("an asset comes from the API endpoint first",
      cp.release_asset("v9", "a.json", {"a.json": "https://api.github.com/x"}) == b"from the api" and len(calls) == 1)

check("git's hash of a file is git's own", cp.blob(b"hello\n") == "ce013625030ba8dba906f756967f9e9ca394464a")
cp.urllib.request.urlopen, calls = scripted(b'{"truncated": true, "tree": []}')
try:
    cp.tree_blobs("v9"); check("a list of files cut short fails", False)
except ValueError:
    check("a list of files cut short fails", True)

api = cp.request("https://api.github.com/x")
cp.os.environ["GITHUB_TOKEN"] = "t"
api = cp.request("https://api.github.com/x")
moved = cp.KeepTokenHome().redirect_request(api, None, 302, "Found", {}, "https://release-assets.githubusercontent.com/a")
check("the token goes to the API and never follows a redirect to another host",
      api.has_header("Authorization") and not moved.has_header("Authorization")
      and not cp.request("https://github.com/x").has_header("Authorization"))

for typed in ("Meets core [v1.9.0](https://github.com/x): the tokens", "the tokens from ouro-ui-core v0.14.0 and the pieces",
              "The tokens are [ouro-ui-core](https://github.com/x) v0.14.0's", 'Text("Dark · ouro-ui-core v0.14.0")',
              "the script is core v1.15.2's release asset", "Core (v0.14.0) has no high-contrast tokens", "`ouro-ui-core` v1.2.3",
              "The tokens are core's v1.2.3", "The radius tokens are new in core v1.9.0", "Meets core 1.17.14", "core at v1.17.14",
              "core tag v1.17.14", "Meets [core](https://github.com/ourostack/ouro-ui-core/releases/tag/v1.17.14)", "/// ported from ouro-ui-core\n/// v0.19.0"):
    check(f"a typed core version is found: {typed!r}", len(cp.typed_core_versions(typed)) == 1)
for lasting in ("/// before core v1.9.0 added `controlRadius`", "since\n/// core v1.9.0", "Core has no high-contrast tokens. OuroHX v1.2.3 does",
                "Meets the ouro-ui-core release that [core-provenance.json](core-provenance.json) names as `coreTag`"):
    check(f"a sentence that stays true after a bump passes: {lasting!r}", cp.typed_core_versions(lasting) == [])

CASES, OTHER = "Tests/OuroHXTests/Specs/turn.cases.json", "Tests/OuroHXTests/Specs/button.spec.json"


def record(**turn):
    pins = {OTHER: {"from": "standard/hx/components/button.spec.json", "sha256": "b"},
            CASES: {"from": "standard/hx/turn.cases.json", "coreTag": "v1.0.0", "sha256": "a", **turn}}
    return {"coreTag": "v2.0.0", "files": {}, "tree": {"coreTag": "v2.0.0", "files": pins},
            "assets": {"Tests/OuroAppTests/Resources/app-host.cases.json": {"coreTag": "v2.0.0", "asset": "app-host.cases.json", "sha256": "c"}}}


package = [CASES, OTHER, "Tests/OuroAppTests/Resources/app-host.cases.json", "Tests/OuroHXTests/TurnTests.swift"]
check("a case file at an older release is a sound record, and is named as behind",
      cp.record_findings(record(), package) == [] and cp.behind(record()) == [(CASES, "v1.0.0")])
check("a case file at the package's own release isn't behind", cp.behind(record(coreTag="v2.0.0")) == [])
for tag in ("main", "v1.0", "", None, "a" * 40):
    check(f"a case file can't be pinned at {tag!r}", len(cp.record_findings(record(coreTag=tag), package)) == 1)
spec_pin = record()
spec_pin["tree"]["files"][OTHER]["coreTag"] = "a" * 40
check("a file that isn't a case file can be pinned at the commit that merged it", cp.record_findings(spec_pin, package) == [])
missing = record()
del missing["tree"]["files"][CASES]
check("a vendored file the record leaves out is found", len(cp.record_findings(missing, package)) == 1)
check("a file recorded from another of core's files is found", len(cp.record_findings(record(**{"from": "standard/hx/replay.cases.json"}), package)) == 1)

root = os.path.dirname(here)
with open(os.path.join(root, "core-provenance.json"), encoding="utf-8") as f:
    real = json.load(f)
files_here = cp.package_files(root)
check("this package's own record is sound", cp.record_findings(real, files_here) == [])
SECTIONS = {"files": lambda r: r["files"], "tree": lambda r: r["tree"]["files"], "assets": lambda r: r["assets"]}
unseen, unmoved, unsourced = [], [], []
for name, pins in SECTIONS.items():
    for path in pins(real):
        def after(change):
            changed = copy.deepcopy(real)
            change(changed)
            return [f for f in cp.record_findings(changed, files_here) if f.startswith(path + ":")]
        if len(after(lambda r: pins(r).pop(path))) != 1:
            unseen.append(path)
        for other, its in SECTIONS.items():
            if other != name and len(after(lambda r: its(r).update({path: pins(r).pop(path)}))) == 0:
                unmoved.append(f"{path} in {other}")
        if name != "files":
            key = "from" if name == "tree" else "asset"
            if len(after(lambda r: pins(r)[path].update({key: "elsewhere/" + os.path.basename(path)}))) != 1:
                unsourced.append(path)
check(f"each of core's files here is found when the record leaves it out {unseen}", unseen == [])
check(f"each is found when it is recorded in another section {unmoved}", unmoved == [])
check(f"each is found when it is recorded from somewhere else {unsourced}", unsourced == [])

sys.exit(1 if failures else 0)
