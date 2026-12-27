#!/usr/bin/env python3
"""CI only: what stalled in a UI test run that failed because of the machine, as Markdown for the app's issue (#558).

    python3 -I scripts/ci-stalls.py <where> <xcodebuild log> [<sample of the app>...]

For each failed test: what XCUITest said, the last step before it (which names what was being read), and what the app's main
thread was doing, when scripts/ci-quiet-watch.sh saved a sample.
"""
import re
import sys
from pathlib import Path

STEP = re.compile(r"^\s*t = +[\d.]+s\s+(.*\S)")
ERROR = re.compile(r": error: -\[(?:[^\].]+\.)?([^\] ]+) ([^\]]+)\] : (.*)")


def stalls(log):
    """(test, what XCUITest said, the step before it), once for each test."""
    seen, step = {}, "no step"
    for line in log.splitlines():
        if found := STEP.match(line):
            step = found[1]
        elif found := ERROR.search(line):
            seen.setdefault(f"{found[1]}/{found[2]}", (found[3][:200], step[:200]))
        elif line.startswith("ci-quiet-watch:"):
            seen.setdefault("the whole run", (line[len("ci-quiet-watch: "):], step[:200]))
    return seen


def main_thread(sample):
    """The innermost calls of the main thread's busiest path, outermost first; None when the sample shows none."""
    lines = iter(sample.splitlines())
    if not any("com.apple.main-thread" in line for line in lines):
        return None
    depth, path = -1, []
    for line in lines:
        call = re.match(r"^([\s+!:|]*)\d+ +(.+?)(?:  \(in .*)?$", line)
        if not call or len(call[1]) <= depth or call[2].startswith("Thread_"):
            break
        depth = len(call[1])
        path.append(call[2])
    return " > ".join(path[-4:]) or None


def report(where, log, samples):
    out = [f"**{where}**", ""]
    for test, (said, step) in stalls(log).items():
        out.append(f"- `{test}`: {said.replace('`', '')}. The step before it: `{step.replace('`', '')}`")
    doing = [path for path in map(main_thread, samples) if path]
    out += [f"- The app's main thread, when it stopped answering: `{path}`" for path in doing]
    return "\n".join(out + ([] if doing else ["- No sample of the app's main thread was saved."])) + "\n"


if __name__ == "__main__":
    text = [Path(name).read_text(errors="replace") for name in sys.argv[2:]]
    print(report(sys.argv[1], text[0], text[1:]), end="")
