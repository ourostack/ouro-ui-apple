#!/usr/bin/env python3
"""Checks core-provenance.json: every vendored file still has the SHA-256 it was pinned with, and that hash is the one
ouro-ui-core's release at coreTag publishes, both in its dist-manifest.json and in the release asset itself.

    python3 -I scripts/check-provenance.py            # local hashes and the release (needs the network)
    python3 -I scripts/check-provenance.py --offline  # local hashes only

A second section, "tree", pins files core keeps in its repository rather than in a release asset (A2UI's catalogs and
conformance cases, the HX component specs, the same-tree cases): each local path maps to its path in ouro-ui-core at the
section's coreTag, or at the file's own coreTag when it has one, and the check compares the file with git's own hash of
it at that tag, read once per tag: downloading each of them ran into GitHub's limits. A file no release has yet is pinned at the core commit that merged it, until a release tag holds it.

A third section, "assets", pins a release asset by its own tag (Ouro Fluid's engine, ouro-fluid.js): the check compares
its SHA-256 with that tag's dist-manifest.json and with the asset itself, as for "files".

It also fails on a core version typed where people read about this package ("Meets core v1.2.3"): a bump changes the
vendored files and core-provenance.json alone, so such a sentence is wrong from the next one on.

Exit codes: 0 ok, 1 error (the check could not run), 2 usage, 3 findings (a hash differs, or a typed core version).
"""
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

CORE = "https://github.com/ourostack/ouro-ui-core/releases/download"
TOOL = "check-provenance"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


API = "https://api.github.com/repos/ourostack/ouro-ui-core/releases"
TREES = "https://api.github.com/repos/ourostack/ouro-ui-core/git/trees"


class KeepTokenHome(urllib.request.HTTPRedirectHandler):
    """Drops the token when the API redirects an asset to its storage host: it is for api.github.com only."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        new = super().redirect_request(req, fp, code, msg, headers, newurl)
        if new is not None and urllib.parse.urlsplit(newurl).hostname != "api.github.com":
            new.remove_header("Authorization")
        return new


urllib.request.install_opener(urllib.request.build_opener(KeepTokenHome))


def request(url: str, accept: "str | None" = None) -> urllib.request.Request:
    """A request with the job's token when it has one (GITHUB_TOKEN), so API downloads don't share an anonymous limit."""
    headers = {"User-Agent": TOOL}
    if accept:
        headers["Accept"] = accept
    token = os.environ.get("GITHUB_TOKEN")
    if token and url.startswith("https://api.github.com/"):
        headers["Authorization"] = f"Bearer {token}"
    return urllib.request.Request(url, headers=headers)


def fetch(url: str, attempts: int = 6, wait: float = 2.0, accept: "str | None" = None) -> bytes:
    """Downloads url. GitHub's own hiccups (a 5xx, a dropped connection, a timeout) are tried again, up to `attempts`
    times, waiting `wait`, then twice that, and so on, a minute in all; a 4xx is the answer and fails at once (#96)."""
    for attempt in range(1, attempts + 1):
        try:
            with urllib.request.urlopen(request(url, accept), timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code < 500 or attempt == attempts:
                raise
        except (urllib.error.URLError, TimeoutError, ConnectionError) as error:
            if attempt == attempts:
                raise
        time.sleep(wait * 2 ** (attempt - 1))
    raise AssertionError("unreachable")


def release_asset(tag: str, name: str, assets: dict[str, str]) -> bytes:
    """A release asset, through the REST API's asset endpoint first. On 2026-11-08 every github.com/.../releases/download
    link answered 504 for hours while the API's endpoint served the same files (#96); the download link is the fallback."""
    if name in assets:
        try:
            return fetch(assets[name], accept="application/octet-stream")
        except Exception:
            pass
    return fetch(f"{CORE}/{tag}/{name}")


def asset_urls(tag: str) -> dict[str, str]:
    """The release's assets by name, as API URLs; empty when the API can't say, so downloads fall back to the links."""
    try:
        return {a["name"]: a["url"] for a in json.loads(fetch(f"{API}/tags/{tag}"))["assets"]}
    except Exception:
        return {}


def blob(data: bytes) -> str:
    """The hash git gives a file with these bytes."""
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()


def tree_blobs(tag: str) -> dict[str, str]:
    """Every file ouro-ui-core has at the tag or commit, with git's hash of it."""
    listing = json.loads(fetch(f"{TREES}/{tag}?recursive=1"))
    if listing["truncated"]:
        raise ValueError("GitHub cut the list of files short")
    return {entry["path"]: entry["sha"] for entry in listing["tree"] if entry["type"] == "blob"}


def tree_tag(pin: dict, section_tag: str) -> str:
    """The core tag a tree file is pinned at: its own `coreTag`, else the section's. Files move to a newer tag one
    group at a time (the component specs at one tag, the A2UI cases at another) without re-vendoring the rest."""
    return pin.get("coreTag", section_tag)


def unreachable(error: Exception) -> bool:
    """Whether a download failed on GitHub's side rather than on a missing file: a 5xx or no answer at all."""
    if isinstance(error, urllib.error.HTTPError):
        return error.code >= 500
    return isinstance(error, (urllib.error.URLError, TimeoutError, ConnectionError))


# "core v1.2.3", "core 1.2.3", "core's v1.2.3", "core at v1.2.3", "[ouro-ui-core](url) v1.2.3's", across a line break
# too, and a link to a core release.
CORE_VERSION = re.compile(
    r"(?P<dated>\b(?:before|since)[\s/]+)?(?:\bouro-ui-)?\bcore\b"
    r"(?:\(https?://[^)\s]*\)|'s\b|\b(?:releases?|version|tag|at|is)\b|[\s/`*\[\](,:])*v?\d+\.\d+\.\d+", re.IGNORECASE)


def typed_core_versions(text: str) -> list[tuple[int, str]]:
    """Each core version the text types, as (line, words). "Before core v1.9.0" and "since core v1.9.0" stay true, so they pass."""
    return [(text.count("\n", 0, m.start()) + 1, " ".join(m.group().split()))
            for m in CORE_VERSION.finditer(text) if not m["dated"]]


def reader_files(root: str) -> list[str]:
    """What a person reads about this package: its README, its docs pages and comments, and the gallery's screens."""
    found = ["README.md"]
    for top in ("Sources", "Examples"):
        for folder, folders, names in os.walk(os.path.join(root, top)):
            folders[:] = [f for f in folders if not f.startswith(".") and f != "build"]
            # Core writes its version into OuroTokens.swift itself.
            found += [os.path.relpath(os.path.join(folder, n), root) for n in names
                      if n.endswith((".md", ".swift")) and n != "OuroTokens.swift"]
    return sorted(found)


def main(argv: list[str]) -> int:
    args = argv[1:]
    if any(a not in ("--offline",) for a in args):
        print(f"{TOOL}: {' '.join(args)}: unknown argument. Fix: python3 -I scripts/check-provenance.py [--offline].", file=sys.stderr)
        return 2
    offline = "--offline" in args
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    try:
        with open(os.path.join(root, "core-provenance.json"), "rb") as f:
            provenance = json.load(f)
        tag = provenance["coreTag"]
        files = provenance["files"]
    except (OSError, KeyError, ValueError) as error:
        print(f"{TOOL}: core-provenance.json: cannot read it ({error}). Fix: restore it from git.", file=sys.stderr)
        return 1

    findings = 0
    for path in reader_files(root):
        with open(os.path.join(root, path), encoding="utf-8") as f:
            for line, words in typed_core_versions(f.read()):
                print(f"{TOOL}: {path}:{line}: \"{words}\" is wrong after the next core bump. Fix: leave the version out, and link to core-provenance.json where a reader needs it.")
                findings += 1
    manifest = None
    if not offline:
        try:
            assets = asset_urls(tag)
            manifest = json.loads(release_asset(tag, "dist-manifest.json", assets))["files"]
        except Exception as error:  # network or a missing release: the check could not run
            fix = ("GitHub kept failing for a minute; rerun the job, the release is likely fine" if unreachable(error)
                   else "check the tag exists at https://github.com/ourostack/ouro-ui-core/releases")
            print(f"{TOOL}: {tag}: cannot download dist-manifest.json ({error}). Fix: {fix}.", file=sys.stderr)
            return 1

    for path, pinned in files.items():
        try:
            with open(os.path.join(root, path), "rb") as f:
                local = sha256(f.read())
        except OSError:
            print(f"{TOOL}: {path}: missing. Fix: download it from {CORE}/{tag}/{os.path.basename(path)}.")
            findings += 1
            continue
        if local != pinned:
            print(f"{TOOL}: {path}: its SHA-256 is {local}, not the pinned {pinned}. Fix: never edit a vendored file; restore it from the {tag} release, or bump coreTag in a token-bump PR.")
            findings += 1
        else:
            print(f"ok    {path} matches its pin")
        if manifest is None:
            continue
        name = os.path.basename(path)
        keys = [k for k in manifest if os.path.basename(k) == name]
        if len(keys) != 1:
            print(f"{TOOL}: {path}: {tag}'s dist-manifest.json has {len(keys)} files named {name}. Fix: pin a file core releases.")
            findings += 1
            continue
        if manifest[keys[0]] != pinned:
            print(f"{TOOL}: {path}: pinned {pinned}, but {tag} released {keys[0]} as {manifest[keys[0]]}. Fix: copy the file from the {tag} release and pin its hash.")
            findings += 1
            continue
        try:
            asset = sha256(release_asset(tag, name, assets))
        except Exception as error:
            fix = ("GitHub kept failing for a minute; rerun the job, the release is likely fine" if unreachable(error)
                   else "check the release still has it")
            print(f"{TOOL}: {name}: cannot download the {tag} asset ({error}). Fix: {fix}.", file=sys.stderr)
            return 1
        if asset != pinned:
            print(f"{TOOL}: {path}: the {tag} release asset hashes to {asset}, not {pinned}. Fix: report it on ourostack/ouro-ui-core; a release asset must match its manifest.")
            findings += 1
        else:
            print(f"ok    {path} matches {tag}'s {keys[0]} and its release asset")

    tree = provenance.get("tree")
    if tree:
        section_tag, trees = tree["coreTag"], {}
        for path, pin in tree["files"].items():
            ttag = tree_tag(pin, section_tag)
            try:
                with open(os.path.join(root, path), "rb") as f:
                    data = f.read()
            except OSError:
                print(f"{TOOL}: {path}: missing. Fix: copy {pin['from']} from ouro-ui-core {ttag}.")
                findings += 1
                continue
            local = sha256(data)
            if local != pin["sha256"]:
                print(f"{TOOL}: {path}: its SHA-256 is {local}, not the pinned {pin['sha256']}. Fix: never edit a vendored file; copy {pin['from']} from ouro-ui-core {ttag}.")
                findings += 1
                continue
            print(f"ok    {path} matches its pin")
            if offline:
                continue
            try:
                if ttag not in trees:
                    trees[ttag] = tree_blobs(ttag)
            except Exception as error:
                fix = "GitHub kept failing for a minute; rerun the job" if unreachable(error) else f"check {ttag} exists in ouro-ui-core"
                print(f"{TOOL}: {ttag}: cannot list ouro-ui-core's files at it ({error}). Fix: {fix}.", file=sys.stderr)
                return 1
            remote = trees[ttag].get(pin["from"], "not there")
            if remote != blob(data):
                print(f"{TOOL}: {path}: git's hash of it is {blob(data)}, but ouro-ui-core {ttag}'s {pin['from']} is {remote}. Fix: copy it from {ttag} and pin its hash.")
                findings += 1
            else:
                print(f"ok    {path} matches ouro-ui-core {ttag}'s {pin['from']}")

    for path, pin in provenance.get("assets", {}).items():
        atag, name = pin["coreTag"], pin["asset"]
        try:
            with open(os.path.join(root, path), "rb") as f:
                local = sha256(f.read())
        except OSError:
            print(f"{TOOL}: {path}: missing. Fix: sh scripts/fetch-fluid-engine.sh, or download {name} from {CORE}/{atag}/{name}.")
            findings += 1
            continue
        if local != pin["sha256"]:
            print(f"{TOOL}: {path}: its SHA-256 is {local}, not the pinned {pin['sha256']}. Fix: never edit a vendored file; download {name} from the {atag} release again.")
            findings += 1
            continue
        print(f"ok    {path} matches its pin")
        if offline:
            continue
        try:
            urls = asset_urls(atag)
            released = json.loads(release_asset(atag, "dist-manifest.json", urls))["files"]
            asset = sha256(release_asset(atag, name, urls))
        except Exception as error:
            fix = "GitHub kept failing for a minute; rerun the job, the release is likely fine" if unreachable(error) else f"check the {atag} release still has {name}"
            print(f"{TOOL}: {name}: cannot download the {atag} release's ({error}). Fix: {fix}.", file=sys.stderr)
            return 1
        keys = [k for k in released if os.path.basename(k) == name]
        if len(keys) != 1 or released[keys[0]] != pin["sha256"] or asset != pin["sha256"]:
            print(f"{TOOL}: {path}: pinned {pin['sha256']}, but {atag} released {name} as {[released[k] for k in keys]} in its manifest and {asset} as its asset. Fix: pin the released hash.")
            findings += 1
        else:
            print(f"ok    {path} matches {atag}'s {keys[0]} and its release asset")

    if findings:
        print(f"{findings} provenance finding(s).")
        return 3
    print(f"core-provenance.json: every vendored file is ouro-ui-core {tag}, byte for byte.")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
