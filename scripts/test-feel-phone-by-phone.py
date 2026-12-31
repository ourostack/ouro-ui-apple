#!/usr/bin/env python3
"""Plays runs through the two steps of feel-phones.yml that say what each phone did (spoonjoy/spoonjoy-apple#945).

    python3 -I scripts/test-feel-phone-by-phone.py
"""
import json
import os
import re
import subprocess
import sys
import tempfile

here = os.path.dirname(os.path.abspath(__file__))
flow = open(os.path.join(here, "..", ".github", "workflows", "feel-phones.yml"), encoding="utf-8").read()


def step(name):
    block = flow.split(f"      - name: {name}\n", 1)[1].split("        run: |\n", 1)[1]
    lines = []
    for line in block.split("\n"):
        if line.strip() and not line.startswith(" " * 10):
            break
        lines.append(line[10:])
    return "\n".join(lines)


LEAVES, SAYS = step("What this phone did, for the job that says it for every phone"), step("What each phone did")
MAX, AIR, BASE, E, MINI, SE = PHONES = ["iPhone 18 Pro Max|iPhone 17 Pro Max", "iPhone Air", "iPhone 17", "iPhone 17e|iPhone 16e", "iPhone 13 mini", "iPhone SE (3rd generation)"]
failures = []


def run(what, goes, title, *words, phones=PHONES, build="success", passed=False, read="success", without=()):
    """goes: (phone, attempt, go, how the tests' step ended, the environment the job had by then)."""
    with tempfile.TemporaryDirectory() as temp:
        for phone, attempt, go, tests, more in goes:
            job = os.path.join(temp, "job")
            file = re.sub(r"[^A-Za-z0-9]", "-", phone)
            subprocess.run(["bash", "-eo", "pipefail", "-c", LEAVES], check=True, env={
                "PATH": os.environ["PATH"], "RUNNER_TEMP": job, "OURO_SIM_DEVICE": phone, "PHONE_FILE": file, "TESTS": tests, "GO": f"{attempt}-{go}", **more})
            os.makedirs(os.path.join(temp, "results"), exist_ok=True)
            os.replace(os.path.join(job, "result", f"{file}--{attempt}-{go}.txt"), os.path.join(temp, "results", f"{file}--{attempt}-{go}.txt"))
        summary = os.path.join(temp, "summary.md")
        done = subprocess.run([sys.executable, "-I", "-c", SAYS], capture_output=True, text=True, env={
            "PATH": os.environ["PATH"], "RUNNER_TEMP": temp, "GITHUB_STEP_SUMMARY": summary, "APP_NAME": "App", "PHONES": json.dumps(phones),
            "BUILD": build, "READ": read, "PASSED": "true" if passed else "false"})
        said = done.stdout + (open(summary, encoding="utf-8").read() if os.path.exists(summary) else "")
    titles = re.findall(r"^::(\w+ title=.*?)::", done.stdout, re.M)
    wrong = [word for word in words if word not in said] + [f"not: {word}" for word in without if word in said]
    if done.returncode or titles != ([title] if isinstance(title, str) else title) or wrong:
        failures.append(what)
        print(f"FAIL: {what}\n{titles}\n{wrong}\n{said}{done.stderr}")
    else:
        print(f"ok: {what}")


def went(phone, tests="success", attempt=1, go=1, **more):
    return phone, attempt, go, tests, more


ALL = "notice title=Every phone passed"
BROKEN = {"OURO_BROKEN_RUNNER": "1"}
# The five runs of the issue.
run("52662413437: two phones got no Mac, and passed on a fresh one", [went(each) for each in (AIR, BASE, E, MINI)] + [went(MAX, go=2), went(SE, go=2)], ALL, "every phone passed", "| iPhone SE (3rd generation) | passed |")
run("52524470479: only the pages got no Mac", [went(each) for each in PHONES], ALL, "still red", passed=True)
run("52377847876: the SE failed, and three others passed on a fresh Mac", [went(AIR), went(BASE), went(MAX, go=2), went(E, go=2), went(MINI, go=2), went(SE, "failure")],
    "error title=Failed on iPhone SE (3rd generation)", "5 of 6 phones passed", "**failed**", without=["Every phone", "every phone", "Not tested"])
run("52320387057: the SE never got a Mac, twice", [went(AIR), went(E), went(MAX, go=2), went(BASE, go=2), went(MINI, go=2)],
    "warning title=Not tested on iPhone SE (3rd generation)", "GitHub gave it no Mac", "Not a pass", without=["Every phone", "every phone", "ailed on"])
run("52296828199: the build never got a Mac", [], "warning title=No phone was tested", "never finished", "| iPhone Air | not tested", build="cancelled", without=["passed"])

run("one failed and one was never tested", [went(each) for each in (AIR, BASE, E, MINI)] + [went(SE, "failure")],
    ["error title=Failed on iPhone SE (3rd generation)", "warning title=Not tested on iPhone 18 Pro Max or iPhone 17 Pro Max"], "4 of 6")
run("a broken Mac, whose tests' step passes, then a pass", [went(SE, **BROKEN), went(SE, go=2)], ALL, phones=[SE])
run("a broken Mac, then none", [went(SE, **BROKEN)], "warning title=Not tested on iPhone SE (3rd generation)", "its Mac failed, not the app", phones=[SE])
run("a broken Mac twice", [went(SE, "skipped", **BROKEN), went(SE, "failure", go=2, OURO_RUNNER_FAILED="1")], "warning title=Not tested on iPhone SE (3rd generation)", "its Mac failed", phones=[SE], without=["ailed on"])
run("a job that stopped before its tests", [went(SE, "")], "warning title=Not tested on iPhone SE (3rd generation)", "before the tests", phones=[SE], build="skipped")
run("tests that never finished", [went(SE, "cancelled")], "warning title=Not tested on iPhone SE (3rd generation)", "before they finished", phones=[SE], build="skipped")
run("a failure whose phone ran again and passed still failed", [went(SE, "failure"), went(SE, go=2)], "error title=Failed on iPhone SE (3rd generation)", phones=[SE], passed=True)
run("a rerun that passed", [went(SE, "failure"), went(SE, attempt=2)], ALL, phones=[SE])
run("a rerun that failed", [went(SE), went(SE, "failure", attempt=2)], "error title=Failed on iPhone SE (3rd generation)", phones=[SE])
run("the tenth rerun is newer than the ninth", [went(SE, "failure", attempt=9), went(SE, attempt=10)], ALL, phones=[SE])
run("every phone passed, though GitHub kept no result", [], ALL, passed=True, read="failure")
run("results GitHub wouldn't give", [], "warning title=Nobody can say what each phone did", "own job", read="failure", without=["passed"])
run("a build that failed", [], "warning title=No phone was tested", "the build failed", build="failure")

# apple-distribution-kit takes a job named "on" a phone as that phone's result.
job = flow.split("\n  results:\n", 1)[1].split("\n    steps:\n", 1)[0]
if " on " in re.search(r"^    name: (.*)$", job, re.M).group(1) or "continue-on-error: true" not in job:
    failures.append("the job's name and result")
    print("FAIL: the job's name says \" on \", or its failure can turn a run red")
sys.exit(1 if failures else 0)
