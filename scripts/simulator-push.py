"""Sends notifications to a simulator for a UI test, which can't: `simctl` can't reach the Mac's simulator service from in there.

    python3 -I scripts/simulator-push.py &
    python3 -I scripts/simulator-push.py --selftest

Ouro Feel's `notificationOpens` leaves `<name>.push` in /tmp/ouro-simulator-push-<your user id>, JSON with `phone`, `app` and
`payload`. This runs `xcrun simctl push` and answers in `<name>.done`: simctl's exit status, a new line and what it said.
It runs until it is stopped; `running` in the folder holds its process id.
"""
import json
import os
import re
import subprocess
import sys
import tempfile
import time


def running(folder):
    """The process id of a helper that already watches the folder, or None."""
    try:
        with open(os.path.join(folder, "running"), encoding="utf-8") as f:
            pid = int(f.read())
        os.kill(pid, 0)
        return pid
    except (OSError, ValueError):
        return None


def write(path, text):
    with open(path + ".part", "w", encoding="utf-8") as f:
        f.write(text)
    os.replace(path + ".part", path)


def send(request, folder, run=subprocess.run):
    phone, app = str(request["phone"]), str(request["app"])
    if not re.fullmatch(r"[0-9A-Fa-f-]{36}", phone) or not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9.-]*", app):
        return 64, f"{phone} and {app} are not a simulator and an app"
    payload = os.path.join(folder, "payload.json")
    write(payload, json.dumps(request["payload"]))
    try:
        ended = run(["/usr/bin/xcrun", "simctl", "push", phone, app, payload], capture_output=True, text=True, timeout=60)
        return ended.returncode, (ended.stdout + ended.stderr).strip()
    except subprocess.TimeoutExpired:
        return 124, "simctl push didn't end in 60 s"


def answer(folder, run=subprocess.run):
    """Sends every notification asked for, once each."""
    for name in sorted(os.listdir(folder)):
        if not name.endswith(".push"):
            continue
        path = os.path.join(folder, name)
        try:
            with open(path, encoding="utf-8") as f:
                status, said = send(json.load(f), folder, run)
        except (ValueError, KeyError, TypeError) as problem:
            status, said = 64, f"the request can't be read: {problem!r}"
        os.remove(path)
        print(f"{name}: {status} {said}", flush=True)
        write(path[:-len(".push")] + ".done", f"{status}\n{said}")


def serve(folder):
    os.makedirs(folder, mode=0o700, exist_ok=True)
    if os.stat(folder).st_uid != os.getuid() or os.path.islink(folder):
        sys.exit(f"{folder} is somebody else's")
    if running(folder):
        sys.exit(f"process {running(folder)} already sends them")
    for old in os.listdir(folder):
        os.remove(os.path.join(folder, old))
    write(os.path.join(folder, "running"), str(os.getpid()))
    print(f"sending what is asked for in {folder}", flush=True)
    while True:
        answer(folder)
        time.sleep(0.2)


def selftest():
    phone, sent = "0" * 8 + "-0000-0000-0000-" + "0" * 12, []

    def run(command, **_):
        with open(command[-1], encoding="utf-8") as f:
            sent.append((command[1:-1], json.load(f)))
        return subprocess.CompletedProcess(command, 3, "", "no such app\n")
    with tempfile.TemporaryDirectory() as folder:
        def asked(text):
            write(os.path.join(folder, "one.push"), text)
            answer(folder, run)
            with open(os.path.join(folder, "one.done"), encoding="utf-8") as f:
                return f.read()
        payload = {"aps": {"alert": {"title": "“Hello”"}}}
        assert asked(json.dumps({"phone": phone, "app": "bot.ouro.fixture", "payload": payload})) == "3\nno such app"
        assert sent == [(["simctl", "push", phone, "bot.ouro.fixture"], payload)], sent
        assert asked("{").startswith("64\n") and asked("[]").startswith("64\n")
        assert asked(json.dumps({"phone": "booted", "app": "a", "payload": {}})).startswith("64\n") and len(sent) == 1
        assert not [n for n in os.listdir(folder) if n.endswith((".push", ".part"))]
        assert running(folder) is None
        write(os.path.join(folder, "running"), str(os.getpid()))
        assert running(folder) == os.getpid()
    print("simulator-push selftest: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 1:
        serve(f"/tmp/ouro-simulator-push-{os.getuid()}")
    else:
        sys.exit(__doc__)
