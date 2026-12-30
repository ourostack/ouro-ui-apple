#!/usr/bin/env python3
"""Proves what a job in ci.yml only reports cannot end it red: no step of a job whose name says "report only" exits
nonzero, because continue-on-error keeps the run green but leaves the job's own check red. The steps in GATES are the
exception: they do gate, and their job's name says so.

    python3 -I scripts/test-report-only-jobs.py
"""
import os
import re
import sys

# Only the first compiles the gallery and Ouro Feel for Release, and what it builds is not a measurement (#270). The second fails
# for the two motion tests that are timed from the touch and passed in six hosted runs in a row (#25).
GATES = {"Build the gallery for Release", "The press and the swipe are smooth"}

here = os.path.dirname(os.path.abspath(__file__))
text = open(os.path.join(here, "..", ".github", "workflows", "ci.yml")).read()
jobs = re.split(r"\n(?=  [A-Za-z0-9_-]+:\n)", text.split("\njobs:\n", 1)[1])
found = []
failures = []
gates = set()
for job in jobs:
    name = re.search(r"^    name: (.*)$", job, re.M)
    if not name or "report only" not in name.group(1):
        continue
    found.append(name.group(1))
    step = None
    for number, line in enumerate(job.splitlines(), 1):
        if line.startswith("      - "):
            step = None
        if named := re.match(r"      (?:- |  )name: (.*)$", line):
            step = named.group(1)
        if step in GATES:
            gates.add(step)
            continue
        if re.search(r"\bexit\s+[1-9]\b|\|\|\s*false\b", line.split("#", 1)[0]):
            failures.append(f"{name.group(1)}: line {number} of the job exits nonzero: {line.strip()}")
if not found:
    failures.append('no job says "report only": the check has nothing to read')
for gate in sorted(GATES - gates):
    failures.append(f"GATES names a step no report-only job has: {gate}")
if failures:
    print("\n".join(failures))
    sys.exit(1)
print(f"{len(found)} report-only job(s) never exit nonzero outside {len(GATES)} gating step(s)")
