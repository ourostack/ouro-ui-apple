#!/usr/bin/env python3
"""Checks that every claim in core's vendored component claim set has a Swift test: python3 -I scripts/check-claims.py

ClaimCoverageTests checks the same, but only on a Mac, and pull requests run no macOS tests. Core updates merge by themselves, so a
claim that is new in core and has no test here would turn main red. This reads the same lists on Linux, before the merge.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LISTS = "Tests/OuroHXTests/ClaimCoverageTests.swift"
CLAIMS = "Sources/OuroHXTesting/Resources/components.claims.json"


def listed(source, name):
    """A list of ClaimCoverageTests, as each claim's proofs."""
    found = re.search(rf"static let {name}: \[String: \[String\]\] = \[(.*?)^(?:    )?\]$|static let {name}: \[String: \[String\]\] = \[:\]", source, re.M | re.S)
    if not found:
        raise SystemExit(f"{LISTS} has no `static let {name}: [String: [String]]`. Fix: scripts/check-claims.py, listed.")
    return {claim: re.findall(r'"([^"]+)"', tests) for claim, tests in re.findall(r'"([^"]+)":\s*\[(.*?)\]', found[1] or "", re.S)}


def problems(claims, source, read):
    proofs, ahead = listed(source, "proofs"), listed(source, "ahead")
    out = [f"The claim {claim} has no Swift test. Fix: write one and list it in {LISTS}, `proofs`." for claim in claims if not proofs.get(claim) and not ahead.get(claim)]
    out += [f"{claim} is in `proofs`, but not in the vendored claim set." for claim in proofs if claim not in claims]
    for claim, tests in [*proofs.items(), *ahead.items()]:
        for test in tests:
            path, _, name = test.partition(": ")
            if not re.search(rf"\b(func|struct|class) {re.escape(name)}\b", read(path) or ""):
                out.append(f"{claim}: {test} does not exist.")
    return out


def main():
    def read(path):
        file = ROOT / path
        return file.read_text(encoding="utf-8") if file.is_file() else None

    claims, source = [claim["id"] for claim in json.loads(read(CLAIMS))["claims"]], read(LISTS)
    # A check that can't fail proves nothing, so it first has to miss a claim nobody has tested and a test that isn't there.
    first = listed(source, "proofs")[claims[0]][0]
    assert len(problems([*claims, "not.tested"], source, read)) == len(problems(claims, source, read)) + 1
    assert problems(claims, source.replace(first, first + "Gone", 1), read) != problems(claims, source, read)
    wrong = problems(claims, source, read)
    for line in wrong:
        print(f"::error::{line}")
    if not wrong:
        print(f"All {len(claims)} component claims have a Swift test.")
    return 1 if wrong else 0


if __name__ == "__main__":
    sys.exit(main())
