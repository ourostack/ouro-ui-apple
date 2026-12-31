#!/usr/bin/env python3
"""Plays runs through the step of feel-phones.yml that says what each phone did (spoonjoy/spoonjoy-apple#945).

    python3 -I scripts/test-feel-phone-by-phone.py

A small server stands in for GitHub's record of a run's jobs. The jobs' names, the steps' names and the conditions come from
the workflow itself, so a change to one that this step depends on fails here.
"""
import http.server
import json
import os
import re
import subprocess
import sys
import tempfile
import threading
import urllib.parse

here = os.path.dirname(os.path.abspath(__file__))
flow = open(os.path.join(here, "..", ".github", "workflows", "feel-phones.yml"), encoding="utf-8").read()
MAX, AIR, BASE, E, MINI, SE = PHONES = ["iPhone 18 Pro Max|iPhone 17 Pro Max", "iPhone Air", "iPhone 17", "iPhone 17e|iPhone 16e", "iPhone 13 mini", "iPhone SE (3rd generation)"]
failures = []


def check(what, right, said=""):
    print(f"{'ok' if right else 'FAIL'}: {what}" + ("" if right else f"\n{said}"))
    if not right:
        failures.append(what)


def job(key):
    return re.split(r"\n  [a-z-]+:\n", flow.split(f"\n  {key}:\n", 1)[1], maxsplit=1)[0]


def value(text, key, indent):
    return re.search(rf"^ {{{indent}}}{key}: (.*)$", text, re.M).group(1)


def holds(expression, **known):
    """A GitHub expression, worked out in Python, with known's dots written as __ and dashes as _."""
    text = re.sub(r"^\$\{\{ (.*) \}\}$", r"\1", expression)
    text = text.replace("&&", " and ").replace("||", " or ")
    text = re.sub(r"!(?!=)", " not ", text).replace("inputs.pages-only", "False")
    text = re.sub(r"\b(?:needs|env)\.[\w.-]+", lambda name: name.group(0).replace(".", "__").replace("-", "_"), text)
    return bool(eval(text, {"always": lambda: True, "success": lambda: False, "cancelled": lambda: False, **known}))


STEPS = re.findall(r"^      - name: (.*)$", job("phone"), re.M)
MARKER = next((name for name in STEPS if "no result" in name), "")
MARKED = value(flow.split(f"      - name: {MARKER}\n", 1)[1], "if", 8)
AT = "a" * 40


def name(phone, go=1, app="App", ref=AT, caller="Feel"):
    text = value(job("phone-again" if go == 2 else "phone"), "name", 4)
    text = text.replace("${{ inputs.name }}", app).replace("${{ inputs.pages-only && 'from' || 'on' }}", "on").replace("${{ matrix.phone }}", phone)
    return f"{caller} / " + text.replace("${{ inputs.app-ref && format(' at {0}', inputs.app-ref) || '' }}", f" at {ref}" if ref else "")


def went(phone, tests="success", attempt=1, go=1, broken=False, **more):
    """One job as GitHub's record has it. broken: its tests gave no result, however their step ended."""
    marked = holds(MARKED, env__OURO_NO_VERDICT="1" if broken else "")
    ends = {"The app's Ouro Feel tests": tests, MARKER: "success" if marked else "skipped", **more.pop("ends", {})}
    return {"name": name(phone, go, **more), "run_attempt": attempt, "status": "completed", "runner_name": "GitHub Actions 7", "conclusion": "success" if tests == "success" else "failure",
            "steps": [{"name": step, "conclusion": ends.get(step, "success")} for step in STEPS]}


def no_mac(phone, attempt=1, go=1, **more):
    return {**went(phone, attempt=attempt, go=go, **more), "conclusion": "cancelled", "runner_name": "", "steps": []}


results = job("stalls")
SAYS = "\n".join(line[10:] for line in results.split("      - name: What each phone did\n", 1)[1].split("        run: |\n", 1)[1].split("\n      - ", 1)[0].split("\n"))


class GitHub(http.server.BaseHTTPRequestHandler):
    answers, asked = [], []

    def do_GET(self):
        url = urllib.parse.urlsplit(self.path)
        query = dict(urllib.parse.parse_qsl(url.query))
        page, size = int(query.get("page", 1)), int(query.get("per_page", 30))
        GitHub.asked.append((url.path, query.get("filter"), self.headers["Authorization"]))
        if page == 1 and len(GitHub.answers) > 1:
            GitHub.now = GitHub.answers.pop(0)
        elif page == 1:
            GitHub.now = GitHub.answers[0]
        body = json.dumps({} if GitHub.now is None else {"jobs": GitHub.now[(page - 1) * size:page * size]}).encode()
        self.send_response(403 if GitHub.now is None else 200)
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, *_):
        pass


server = http.server.HTTPServer(("127.0.0.1", 0), GitHub)
threading.Thread(target=server.serve_forever, daemon=True).start()


def run(what, jobs, title, *words, phones=PHONES, attempt=1, build="success", passed=False, without=(), ref=AT, answers=None, phone="failure", again=(), listed=True):
    """jobs: the record. answers: several in turn, when it changes while the step waits. None is a refusal. listed: the record has the note's own job."""
    own = {"name": f"Feel / {value(results, 'name', 4)}".replace("${{ inputs.name }}", "App"), "run_attempt": attempt, "status": "in_progress", "runner_name": "GitHub Actions 9", "steps": []}
    GitHub.answers = [None if each is None else each + [own] * listed for each in (answers or [jobs])]
    GitHub.asked = []
    with tempfile.TemporaryDirectory() as temp:
        summary = os.path.join(temp, "summary.md")
        done = subprocess.run([sys.executable, "-I", "-c", SAYS], capture_output=True, text=True, env={
            "PATH": os.environ["PATH"], "GITHUB_STEP_SUMMARY": summary, "APP_NAME": "App", "APP_REF": ref, "PHONES": json.dumps(phones), "BUILD": build, "PHONE": phone, "AGAIN": json.dumps(list(again)),
            "PASSED": "true" if passed else "false", "GH_TOKEN": "t", "GITHUB_API_URL": f"http://127.0.0.1:{server.server_port}", "GITHUB_REPOSITORY": "o/app",
            "GITHUB_RUN_ID": "5", "GITHUB_RUN_ATTEMPT": str(attempt), "RUNNER_NAME": "GitHub Actions 9", "WAIT": "0"})
        said = done.stdout + (open(summary, encoding="utf-8").read() if os.path.exists(summary) else "")
    titles = re.findall(r"^::(\w+ title=.*?)::", done.stdout, re.M)
    wrong = [word for word in words if word not in said] + [f"not: {word}" for word in without if word in said]
    wrong += [f"asked {each}" for each in GitHub.asked if each != ("/repos/o/app/actions/runs/5/jobs", "all", "Bearer t")]
    check(what, not done.returncode and titles == ([title] if isinstance(title, str) else title) and not wrong, f"{titles}\n{wrong}\n{said}{done.stderr}")


ALL = "notice title=Every phone passed"
FAILED, UNTESTED, UNKNOWN = f"error title=Failed on {SE}", f"warning title=Not tested on {SE}", f"warning title=Not known for {SE}"
STOPPED = "gave no full result"
one = {"phones": [SE], "build": "skipped"}
# The five runs of the issue.
run("52662413437: two phones got no Mac, and passed on a fresh one", [went(each) for each in (AIR, BASE, E, MINI)] + [no_mac(MAX), no_mac(SE), went(MAX, go=2), went(SE, go=2)],
    ALL, "every phone passed", f"| {SE} | passed |")
first = [went(BASE)] + [no_mac(each) for each in PHONES if each != BASE] + [no_mac(each, go=2) for each in (MAX, AIR, E, MINI)] + [went(SE, go=2)]
run("52524470479: only two phones were tested", first, "warning title=Not tested on iPhone 18 Pro Max or iPhone 17 Pro Max%2C iPhone Air%2C iPhone 17e or iPhone 16e%2C iPhone 13 mini", "2 of 6", "it never got a Mac", without=["every phone"])
run("52524470479 again: every phone passed", first + [went(each, attempt=2) for each in PHONES], ALL, attempt=2)
run("52377847876: the SE failed, and three others passed on a fresh Mac", [went(AIR), went(BASE), went(SE, "failure")] + [each for phone in (MAX, E, MINI) for each in (no_mac(phone), went(phone, go=2))],
    FAILED, "5 of 6 phones passed", "**failed**", without=["Every phone", "every phone", "Not tested"])
run("52320387057: the SE never got a Mac, twice", [went(AIR), went(E), no_mac(SE), no_mac(SE, go=2)] + [each for phone in (MAX, BASE, MINI) for each in (no_mac(phone), went(phone, go=2))],
    UNTESTED, "it never got a Mac", "Not a pass", without=["Every phone", "every phone", "ailed on"])
run("52296828199: the build never got a Mac", [], "warning title=No phone was tested", "never finished", build="cancelled", phone="skipped", without=["passed"])

run("one failed and one was never tested", [went(each) for each in (AIR, BASE, E, MINI)] + [went(SE, "failure"), no_mac(MAX)],
    [FAILED, "warning title=Not tested on iPhone 18 Pro Max or iPhone 17 Pro Max"], "4 of 6")
run("a Mac that broke, whose tests' step passes, then a pass", [went(SE, broken=True), went(SE, go=2)], ALL, again=[SE], **one)
run("a Mac that broke, and the run was cancelled before a fresh one", [went(SE, broken=True)], UNTESTED, STOPPED, **one)
run("no result twice, whatever the reason", [went(SE, "skipped"), went(SE, "failure", go=2, broken=True)], UNTESTED, STOPPED, without=["ailed on", "Mac", "the app"], again=[SE], **one)
run("a Mac that broke, then none", [went(SE, broken=True), no_mac(SE, go=2)], UNTESTED, STOPPED, without=["never got"], again=[SE], **one)
run("no Mac, then one that broke", [no_mac(SE), went(SE, "failure", go=2, broken=True)], UNTESTED, STOPPED, without=["never got"], again=[SE], **one)
run("a Mac that broke, and a rerun with none", [went(SE, broken=True), no_mac(SE, attempt=2)], UNTESTED, STOPPED, without=["never got"], attempt=2, **one)
run("tests that were cancelled", [went(SE, "cancelled")], UNTESTED, STOPPED, **one)
run("a Mac that was lost during its tests", [went(SE, None, ends={MARKER: None})], UNKNOWN, without=["passed |", "ailed on"], **one)
run("a Mac that was lost right after its tests' step", [went(SE, ends={MARKER: None})], UNKNOWN, **one)
run("the same after a failure", [no_mac(SE), went(SE, "failure", go=2, ends={MARKER: None})], UNKNOWN, without=["ailed on"], again=[SE], **one)
run("a failure whose phone ran again and passed still failed", [went(SE, "failure"), went(SE, go=2)], FAILED, again=[SE], **one)
run("a rerun that passed", [went(SE, "failure"), went(SE, attempt=2)], ALL, attempt=2, **one)
run("a rerun that failed", [went(SE), went(SE, "failure", attempt=2)], FAILED, attempt=2, **one)
run("a rerun that got no Mac takes no pass back", [went(SE), no_mac(SE, attempt=2), no_mac(SE, attempt=2, go=2)], ALL, attempt=2, **one)
run("a rerun that got no Mac clears no failure", [went(SE, "failure"), no_mac(SE, attempt=2)], FAILED, attempt=2, **one)
run("the tenth rerun is newer than the ninth", [went(SE, "failure", attempt=9), went(SE, attempt=10)], ALL, attempt=10, **one)
run("a record of more than one page", [{**went(AIR), "name": f"Other {each}"} for each in range(230)] + [went(SE, "failure")], FAILED, **one)
run("a record a moment behind the jobs", None, ALL, answers=[[], [{**went(SE, None), "status": "in_progress"}], [went(SE, ends={MARKER: None})], [went(SE)]], **one)
run("a refusal, then the record", None, FAILED, answers=[None, [went(SE, "failure")]], **one)
run("another check of the same phone in the run", [went(SE), went(SE, "failure", caller="Pro feel"), went(SE, "failure", app="App pages")], ALL, **one)
run("no app-ref, and a phone whose name begins another's", [went(BASE, ref=""), went(E, "failure", ref="")], "error title=Failed on iPhone 17e or iPhone 16e", "1 of 2", phones=[BASE, E], ref="")
run("a record that never catches up", [{**went(SE, None), "status": "in_progress"}], UNKNOWN, **one)
run("a record that never catches up, then refusals", None, UNKNOWN, answers=[[{**went(SE, None), "status": "in_progress"}], None], **one)
run("a record without this attempt's job", [went(SE)], UNKNOWN, without=["very phone passed"], attempt=2, **one)
run("the same after an attempt that failed", [went(SE, "failure")], UNKNOWN, "it failed in an earlier attempt", without=["very phone passed"], attempt=2, **one)
run("a lost Mac after an attempt that failed", [went(SE, "failure"), went(SE, None, attempt=2, ends={MARKER: None})], UNKNOWN, "it failed in an earlier attempt", attempt=2, **one)
run("a record without the note's own job", [went(SE, caller="Other")], "warning title=This note can't say what each phone did", listed=False, **one)
run("a record without the fresh Mac's job", [no_mac(SE)], UNKNOWN, again=[SE], **one)
run("a phone that never started this time keeps its result", [went(SE, "failure")], FAILED, attempt=2, phone="skipped", **one)
run("every phone passed, though GitHub gave no record", None, ALL, passed=True, answers=[None])
run("no record at all", None, "warning title=This note can't say what each phone did", "actions: read", answers=[None], without=["passed"])
run("a build that failed", [], "warning title=No phone was tested", "the build failed", build="failure", phone="skipped")
run("a build that failed, and no record", None, "warning title=No phone was tested", answers=[None], build="failure", phone="skipped")
run("a rerun whose build failed, with no earlier phone in the record", [], "warning title=No phone was tested on this attempt", "this attempt says nothing", attempt=2, build="failure", phone="skipped")
for build in ("failure", "cancelled"):
    run(f"a rerun whose build ended in {build}, after a failure", [went(SE, "failure")] + [went(each) for each in PHONES[:5]], FAILED, "5 of 6", attempt=2, build=build, phone="skipped")
    run(f"a rerun whose build ended in {build}, after every phone passed", [went(each) for each in PHONES], ALL, attempt=2, build=build, phone="skipped")

# What the workflow says without a record, and when it says it.
PASSED = value(results, "PASSED", 10)


def passes(phone, again, broken="success", phones="[]"):
    return holds(PASSED, needs__phone__result=phone, needs__phone_again__result=again, needs__broken__result=broken, needs__broken__outputs__phones=phones)


check("without a record, every phone passed when none waited, or the waiting ones then passed",
      passes("success", "skipped") and passes("success", "success", phones='["x"]'))
check("without a record, it calls nothing else a pass", not any((
    passes("success", "skipped", phones='["x"]'), passes("success", "skipped", broken="failure"), passes("success", "failure", phones='["x"]'),
    passes("success", "cancelled", phones='["x"]'), passes("failure", "skipped"), passes("failure", "success", phones='["x"]'), passes("cancelled", "success", phones='["x"]'), passes("cancelled", "skipped", broken="skipped", phones=""))))
for ended in ("success", "failure", "cancelled", "skipped"):
    check(f"it runs when the phones ended in {ended}", holds(value(results, "if", 4), needs__phone__result=ended), value(results, "if", 4))
check("tests that gave a result aren't said to have given none", not holds(MARKED, env__OURO_NO_VERDICT=""))
# apple-distribution-kit takes a job named "on" a phone as that phone's result, and an app may not grant more than it has. One more job is
# one more GitHub may never give a machine, which turns a run red.
check("its name is no phone's, it can't turn a run red, and it asks for no permission",
      " on " not in value(results, "name", 4) and "\n    continue-on-error: true\n" in results and "\n    permissions:" not in results
      and re.findall(r"^  ([a-z-]+):$", flow.split("\njobs:\n", 1)[1], re.M) == ["build", "phone", "broken", "phone-again", "pages", "stalls"])
sys.exit(1 if failures else 0)
