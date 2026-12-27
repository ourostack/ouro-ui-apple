#!/usr/bin/env python3
"""Checks that the workflows apps call from main still work for an app on the newest release (#616).

    python3 -I scripts/check-app-workflows.py [tag]      against the newest vX.Y.Z tag, or the commit named
    python3 -I scripts/check-app-workflows.py --selftest

An app can call feel-phones.yml, or any other workflow here that takes a `tooling-ref`, at main with the scripts of the version it is
on. A merge here then reaches the app before the scripts it was written with do. This fails when such a workflow
- runs a script the newest release lacks, in a step that can't do without it. A step can when it tests for the file first
  (`if [ -f tooling/scripts/new.sh ]; then ... fi`, or `hashFiles('tooling/scripts/new.sh') != ''` in its `if:`), when the call ends in
  `|| true`, or when the step or its job has `continue-on-error: true`. A script it goes without is listed, not failed.
- gives a script an option the release's copy doesn't know: that copy never names it, or its usage lines give it to another
  subcommand only. A call that ends in `|| true`, or in `||` and the same script without the option, can do without it.
- is gone, drops or retypes an input or a secret the release's copy has, or requires one that copy doesn't.
- asks for a permission the release's copy doesn't: GitHub refuses the whole run when the app's job didn't grant it.

It can't see arguments in another order, output the release's copy writes differently, or a Swift product it lacks. The feel-phones
job in ci.yml runs the real thing on main, though not what a phone does after the Mac failed it.
"""
import json
import os
import posixpath
import re
import subprocess
import sys

FOLDER = ".github/workflows/"
# What no app uses any more, so it can go although the newest release still has it: "workflow.yml", or "workflow.yml input name".
RETIRED = set()
# Ruby reads YAML on the runner and on a Mac with nothing to install, and gives each alias its step's content.
RUBY = "require 'yaml'; require 'json'; t = STDIN.read; puts JSON.dump(YAML.respond_to?(:unsafe_load) ? YAML.unsafe_load(t) : YAML.load(t))"


def git(*args):
    return subprocess.run(["git", *args], capture_output=True, text=True)


def parse(text):
    done = subprocess.run(["ruby", "-e", RUBY], input=text, capture_output=True, text=True)
    if done.returncode:
        raise SystemExit("A workflow isn't YAML that Ruby can read: " + done.stderr.strip())
    return json.loads(done.stdout)


def called(workflow):
    """What stands under `on: workflow_call:`. YAML reads the key `on` as true."""
    on = workflow.get("true", workflow.get("on"))
    return (on.get("workflow_call") or {}) if isinstance(on, dict) else {}


def shell(text):
    """Without comments, and with each command that goes on over several lines on one."""
    def bare(line):
        for mark in re.finditer(r"(?:^|\s)#", line):
            before = line[:mark.start()]
            if before.count('"') % 2 == 0 and before.count("'") % 2 == 0:
                return before
        return line
    return re.sub(r"\\\n\s*", " ", "\n".join(bare(line) for line in text.split("\n")))


def resolve(path, folder):
    """A path as seen from the runner's workspace, or None when a variable hides where it is."""
    path = re.sub(r"^(\$GITHUB_WORKSPACE|\$\{GITHUB_WORKSPACE\}|\$\{\{ github\.workspace \}\})/?", "/", path.strip("\"'"))
    if path.startswith("$") or folder is None:
        return None
    return posixpath.normpath(path[1:] or "." if path.startswith("/") else posixpath.join(folder, path))


def folder_at(text, at, folder):
    """The folder a command at <at> runs in: the step's own, or where the last `cd` before it went. One in brackets ends with them."""
    for cd in re.finditer(r"(?<![\w-])cd\s+([^\s;&|)]+)", text[:at]):
        depth = 0
        for mark in re.findall(r"[()]", text[cd.end():at]):
            depth += 1 if mark == "(" else -1
            if depth < 0:
                break
        if depth >= 0:
            folder = resolve(cd.group(1), folder)
    return folder


def lets_go(rest):
    """Whether the command a call stands in, given what follows the call, ends well when the call fails."""
    rest = rest.lstrip("\"'")
    while (shorter := re.sub(r"\$\([^()]*\)", "", rest)) != rest:
        rest = shorter
    rest = re.sub(r"""'[^'\n]*'|"(?:[^"\\\n]|\\.)*\"""", "", rest)
    end = re.search(r"\|\|\s*(?:true|:|echo|printf)(?:\W(.*)|$)", re.split(r";|\n", rest, maxsplit=1)[0])
    return end is not None and not re.search(r"\bexit\b", end.group(1) or "")


def guarded(text, at, target, folder):
    """Whether a test for the file <target> decides if the call at <at> runs."""
    def tested(start, end):
        """True when text[start:end] tests that the file is there, False when it tests that it isn't, None for neither."""
        for test in re.finditer(r"""(?:\[\[?|\btest)\s+(!\s+)?-[efrsx]\s+("[^"]*"|'[^']*'|[^\s;\]]+)[^&|;\n]*""", text[start:end]):
            if resolve(test.group(2), folder_at(text, start + test.start(), folder)) == target:
                return not test.group(1), start + test.end()
        return None, end
    # Words in quotes are no `if`. The text keeps its length, so places in it still match.
    plain = re.sub(r"""'[^'\n]*'|"(?:[^"\\\n]|\\.)*\"""", lambda quoted: "_" * len(quoted.group(0)), text[:at])
    words = [(word.group(1), word.start(1)) for word in re.finditer(r"(?:(?<=[\s;(&|])|^)(if|then|elif|else|fi)(?=[\s;)]|$)", plain)]
    open_ifs = []  # For each `if` around the place reached: [the file is there in this branch, and in the next].
    for (word, start), (_, end) in zip(words, words[1:] + [("", at)]):
        if word in ("if", "elif"):
            there, _ = tested(start, end)
            sure = bool(word == "elif" and open_ifs and open_ifs[-1][1])
            if word == "elif" and open_ifs:
                open_ifs.pop()
            open_ifs.append([sure or there is True, sure or there is False])
        elif word == "then" and open_ifs and open_ifs[-1][1] and re.search(r"\bexit 0\b", plain[start:end]):
            return True  # It ended there without the file.
        elif word == "else" and open_ifs:
            open_ifs[-1][0] = open_ifs[-1][1]
        elif word == "fi" and open_ifs:
            open_ifs.pop()
    if any(branch[0] for branch in open_ifs):
        return True
    for line in re.finditer(r"[^;\n]+", text[:at]):
        there, after = tested(line.start(), line.end())
        rest = plain[after:line.end()] if there is not None else ""
        if re.search(r"\|\|\s*exit 0\b" if there else r"&&\s*exit 0\b", rest):
            return True
        if there is not None and line.end() == at and not re.search(r"\b(if|elif)\b", line.group(0)) and ("&&" if there else "||") in rest:
            return True
    return False


def arguments(rest):
    """What follows a script's name, up to where its command ends."""
    return re.match(r"""["']?((?:"(?:[^"\\]|\\.)*"|'[^']*'|>&|&>|[^"'\n;|&)])*)""", rest)


def options(text, use):
    """(the call's first word, its --options, whether the step goes on when the script refuses one)."""
    given = arguments(text[use.end():])
    words = given.group(1)
    if '"$@"' in words:
        words += "".join(" " + arguments(text[put.end():]).group(1) for put in re.finditer(r"\bset\s+--(?=\s)", text[:use.start()]))
    after = text[use.end() + given.end():]
    again = re.match(r"\s*\|\|\s*([^;\n|&]*)", after)
    first = re.match(r"\s*([a-z][\w-]*)(?=\s|$)", given.group(1))
    return (first.group(1) if first else "", sorted(set(re.findall(r"(?<![\w-])--[a-z][\w-]*", words))),
            lets_go(text[use.end():]) or bool(again and use.group(0) in again.group(1)))


def knows(source, script, word, option):
    """Whether a copy of a script takes <option> after the subcommand <word>, as far as its text says."""
    named = re.compile(re.escape(option) + r"(?![\w-])")
    if not named.search(source):
        return False
    # A usage line, with those that carry it on: "    python3 -I scripts/x.py wait <name> [--quick]   # what it does".
    usage = re.findall(r"^#?[ \t]*(?:python3 -I |sh )?(?:scripts/)?%s[ \t]+(\S+)(.*(?:\n#?[ \t]+[\[-].*)*)" % re.escape(posixpath.basename(script)), source, re.M)
    own = [line for name, line in usage if name == word]
    return not own or any(named.search(line) for line in own) or not any(named.search(line) for _, line in usage)


def calls(step, folder="."):
    """(script, whether the step can do without it, how it could, what `options` says of the call) for each script of tooling a step
    uses. <folder> is where its job's commands run."""
    start = posixpath.normpath(step.get("working-directory") or folder)
    texts = [(shell(step.get("run") or ""), start)]
    # An action, and a github-script's text, start from the workspace.
    texts += [(value, ".") for value in [step.get("uses"), *(step.get("with") or {}).values(), *(step.get("env") or {}).values()]
              if isinstance(value, str)]
    for text, folder in texts:
        for use in re.finditer(r"[\w$.{}/-]*\b(?:scripts|tooling)/[\w$.{}/-]*[\w}]|[\w$.{}/-]*\.github/[\w./-]*\w", text):
            written, here = use.group(0), folder_at(text, use.start(), folder)
            target = resolve(written, here)
            if target is None and "tooling" in text and "scripts/" in written:
                target, here = "tooling/scripts/" + written.split("scripts/", 1)[1], "."
            if target is None or not re.match(r"tooling/(?!\.build)", target):
                continue
            if re.search(r"-[efrsx]\s+[\"']?$", text[:use.start()]) or re.match(r"\s*(echo|printf)\b", re.split(r"[;\n(|&]|\bthen\b|\belse\b|\bdo\b", text[:use.start()])[-1]):
                continue  # Only tested for, or named in a message.
            condition = re.search(r"hashFiles\(\s*'%s(?:/[^']*)?'\s*\)(?!\s*==)" % re.escape(target), str(step.get("if", "")))
            fine = bool(step.get("continue-on-error") is True or condition or lets_go(text[use.end():]) or guarded(text, use.start(), target, folder))
            if text == step.get("uses"):
                how = f"give the step `if: hashFiles('{target}/action.yml') != ''`"
            else:
                how = f"put the call in `if [ -f {posixpath.relpath(target, here or '.')} ]; then ... fi`"
            word, given, goes_on = options(text, use)
            yield target.split("/", 1)[1], fine, how, (word, given, goes_on or step.get("continue-on-error") is True)


def takes(workflow):
    """{"input name": (type, required)}, and the same for secrets."""
    return {f"{kind[:-1]} {name}": ((about or {}).get("type"), bool((about or {}).get("required")))
            for kind in ("inputs", "secrets") for name, about in (called(workflow).get(kind) or {}).items()}


def asks(workflow):
    """The permissions its jobs ask for, as "scope: level"."""
    found = set()
    for each in [workflow, *workflow["jobs"].values()]:
        wanted = each.get("permissions")
        found |= {f"{scope}: {level}" for scope, level in wanted.items() if level != "none"} if isinstance(wanted, dict) else {wanted} - {None}
    return found


def problems(name, now, then, here, there, release):
    """What breaks for an app on <release>, and what it goes without. <now> and <then> are main's and the release's copy of a workflow,
    parsed, or None; <here> says whether main has a file, and <there> gives the release's text of it, or None."""
    broken, without = [], []
    if now is None:
        if name not in RETIRED:
            broken.append(f"{name} is gone, and an app that calls it at main can't run. Fix: keep it. "
                          "Once no app calls it, name it in RETIRED in scripts/check-app-workflows.py.")
        return broken, without
    for job, about in now["jobs"].items():
        folder = next((run["working-directory"] for each in (about, now) for run in [(each.get("defaults") or {}).get("run") or {}]
                       if run.get("working-directory")), ".")
        for step in about.get("steps") or []:
            for script, fine, how, (word, given, goes_on) in calls(step, folder):
                where = f"{name}: the job `{job}`" + (f", step \"{step['name']}\"," if step.get("name") else "")
                if "$" in script:
                    broken.append(f"{where} uses {script}, and this check can't tell which script that is. Fix: write each name out.")
                elif not here(script):
                    broken.append(f"{where} uses {script}, which this commit doesn't have.")
                elif (source := there(script)) is not None:
                    for option in given:
                        if knows(source, script, word, option):
                            continue
                        call = f"{script} {word}".strip()
                        if goes_on or about.get("continue-on-error") is True:
                            without.append(f"{name}: {release}'s {call} has no {option}, and the workflow goes on without it.")
                        else:
                            broken.append(f"{where} gives {call} the option {option}, which {release}'s copy doesn't know, so it fails in an "
                                          f"app that uses {release}'s scripts. Fix: end the call in `||` and the same call without {option}.")
                elif fine or about.get("continue-on-error") is True:
                    without.append(f"{name}: {release} lacks {script}, and the workflow goes on without it.")
                else:
                    broken.append(f"{where} uses {script}, which {release} lacks, so it fails in an app that uses {release}'s scripts. "
                                  f"Fix: {how}.")
    if then is not None:
        old, new = takes(then), takes(now)
        for each, (kind, _) in old.items():
            if each not in new and f"{name} {each}" not in RETIRED:
                broken.append(f"{name}: the {each} is gone, so GitHub refuses the run of an app that passes it. Fix: keep it. "
                              f"Once no app passes it, name \"{name} {each}\" in RETIRED in scripts/check-app-workflows.py.")
            elif each in new and new[each][0] != kind:
                broken.append(f"{name}: the {each} was a {kind} and is now a {new[each][0]}. Fix: keep its type, or add another.")
        for each, (_, required) in new.items():
            if required and not old.get(each, (None, False))[1]:
                broken.append(f"{name}: the {each} is required now, and an app that works today may not pass it. Fix: make it optional.")
        had = asks(then)
        for each in sorted(asks(now) - had):
            if each.replace(": read", ": write") not in had:
                broken.append(f"{name}: a job asks for `{each}`, which no job did in {release}. GitHub refuses the whole run of an app that "
                              "doesn't grant it. Fix: leave the job's `permissions` out, so it has the app's, and do without when it lacks one.")
    return list(dict.fromkeys(broken)), list(dict.fromkeys(without))


def compare(now, then, here, there, release):
    """The same for every workflow that takes a tooling-ref, here or in the release. Each side is {name: parsed workflow}."""
    broken, without, seen = [], [], []
    for name in sorted({*now, *then}):
        if any("input tooling-ref" in takes(side[name]) for side in (now, then) if name in side):
            seen.append(name)
            more = problems(name, now.get(name), then.get(name), here, there, release)
            broken, without = broken + more[0], without + more[1]
    if not seen:
        broken.append("No workflow takes a tooling-ref, so there is nothing to check. Fix: scripts/check-app-workflows.py.")
    return broken, without, seen


def newest():
    tags = git("tag", "--list", "v*", "--sort=-v:refname").stdout.split()
    return next((tag for tag in tags if re.fullmatch(r"v\d+\.\d+\.\d+", tag)), None)


def check(release):
    if not release or git("rev-parse", "--verify", "--quiet", f"{release}^{{commit}}").returncode:
        raise SystemExit("There is no release to compare with. Fix: check out with fetch-depth: 0, which brings the tags.")
    names = git("ls-tree", "--name-only", release, FOLDER).stdout.split()
    names = [path for path in names if path.endswith((".yml", ".yaml"))]
    then = {os.path.basename(path): parse(git("show", f"{release}:{path}").stdout) for path in names}
    now = {}
    for name in [each for each in os.listdir(FOLDER) if each.endswith((".yml", ".yaml"))]:
        with open(FOLDER + name, encoding="utf-8") as file:
            now[name] = parse(file.read())

    def there(path):
        shown = git("show", f"{release}:{path}")
        return None if shown.returncode else shown.stdout
    broken, without, seen = compare(now, then, os.path.exists, there, release)
    for line in without:
        print(f"::notice title=Not in {release} yet::{line}")
    for line in broken:
        print(f"::error title=Breaks apps on {release}::{line}")
    if broken:
        raise SystemExit(1)
    print(f"{', '.join(seen)}: every script, option, input and permission fits an app on {release}")


def selftest():
    def flow(steps, job="", inputs="", top="", needs="    needs: other\n"):
        return parse(f"on:\n  workflow_call:\n    inputs:\n      tooling-ref: {{ type: string }}\n{inputs}\n{top}\njobs:  # all\n"
                     f"  phone:\n    runs-on: x\n{needs}{job}    steps:\n{steps}  other:\n    steps:\n      - run: echo\n")
    old = flow("      - run: echo\n")

    def verdict(steps, job="", **more):
        broken, without, _ = compare({"w.yml": flow(steps, job, **more)}, {"w.yml": old}, lambda path: True, lambda path: None if "new" in path else OLD, "v1")
        return "broken" if broken else "without" if without else "fine"

    OLD = """
    python3 -I scripts/old.sh wait <name> [s] [--quick]   # waits
    python3 -I scripts/old.sh long <name>
        [--far]
    python3 -I scripts/old.sh quiet <name>   # is quiet

    It takes --unlisted and --quicker too.
    """

    def run(command, folder=None):
        lines = "".join(f"          {line}\n" for line in command.split("\n"))
        return "      - name: a\n" + (f"        working-directory: {folder}\n" if folder else "") + "        run: |\n" + lines
    new, old_sh = "sh tooling/scripts/new.sh", "sh tooling/scripts/old.sh"
    for command, folder, want in [
        ("sh tooling/scripts/old.sh", None, "fine"),
        (new, None, "broken"),
        ('python3 -I "$GITHUB_WORKSPACE/tooling/scripts/new.py" run', "app", "broken"),
        ("scripts/new.sh", "tooling", "broken"),
        ("./scripts/new.sh", "tooling", "broken"),
        ("sh ../tooling/scripts/new.sh", "app", "broken"),
        ("(cd ../tooling && sh scripts/new.sh)", "app", "broken"),
        ("cd tooling && sh scripts/new.sh", None, "broken"),
        ('tools="$GITHUB_WORKSPACE/tooling"\nsh "$tools/scripts/new.sh"', None, "broken"),
        ('echo "Phone # $N"; ' + new, None, "broken"),
        ('(cd "$GITHUB_WORKSPACE/app" && a "$(b)")\nsh scripts/new.sh', "tooling", "broken"),
        ("(cd app && xcodegen generate)\n" + new, None, "broken"), ("(cd tooling && swift build)\nsh app/scripts/new.sh", None, "fine"),
        ("for s in old new; do sh tooling/scripts/$s.sh; done", None, "broken"),
        # The app's own, a comment, or a message.
        ("scripts/new.sh", "app", "fine"), ("cd app && sh scripts/new.sh", None, "fine"), ("sh app/scripts/new.sh", None, "fine"),
        ("echo  # tooling/scripts/new.sh reads it\n# " + new, None, "fine"),
        ("echo '::error::Run tooling/scripts/new.sh by hand'", None, "fine"),
        # A failure that is let go, or isn't.
        (new + " || true", None, "without"), (new + " || :", None, "without"), (new + " || echo '::warning::no'", None, "without"),
        (new + " && echo ok || true", None, "without"), (new + " 'a; b' || true", None, "without"),
        (new + ' "$(if a; then echo b; fi)" \\\n  > c || true', None, "without"), ('a="$(' + new + ' || true)"', None, "without"),
        (new + " || echo bad && exit 1", None, "broken"),
        (new + " || sh tooling/scripts/old.sh", None, "broken"), (new + "; echo || true", None, "broken"), (new + "\necho || true", None, "broken"),
        # A test for the file, seen from where the command runs, that decides on this call.
        (f"if [ -f tooling/scripts/new.sh ]; then {new}; fi", None, "without"),
        (f"if test -e tooling/scripts/new.sh\nthen\n  if a; then b; fi\n  {new}\nfi", None, "without"),
        ('if [ -x "../tooling/scripts/new.sh" ]; then sh ../tooling/scripts/new.sh; fi', "app", "without"),
        ("if [ -r scripts/new.sh ]; then sh scripts/new.sh; fi", "tooling", "without"),
        ("if [ -f tooling/scripts/new.sh ]; then sh scripts/new.sh; fi", "tooling", "broken"),
        ("if [ -f tooling/scripts/new.sh ]; then sh ../tooling/scripts/new.sh; fi", "app", "broken"),
        (f"[ -s tooling/scripts/new.sh ] && {new}", None, "without"), (f"[ ! -f tooling/scripts/new.sh ] || {new}", None, "without"),
        (f"[ ! -f tooling/scripts/new.sh ] && {new}", None, "broken"),
        (f"if [ ! -f tooling/scripts/new.sh ]; then exit 0; fi\n{new}", None, "without"),
        (f"if [ ! -f tooling/scripts/new.sh ]; then echo no; else {new}; fi", None, "without"),
        (f"if [ ! -f tooling/scripts/new.sh ]; then echo no; fi\n{new}", None, "broken"),
        (f"if [ -f tooling/scripts/new.sh ]; then echo; else {new}; fi", None, "broken"),
        (f"if [ -f tooling/scripts/new.sh ]; then {new} a; fi\n{new} b", None, "broken"),
        (f"if [ -f tooling/scripts/new.sh ]; then echo has it; fi\nif a; then\n  {new}\nfi", None, "broken"),
        (f"if [ -f tooling/scripts/new.sh ]; then if a; then {new} a; else {new} b; fi; {new} c; fi", None, "without"),
        (f"if a; then b; elif [ -f tooling/scripts/new.sh ]; then echo 'no fi here'; {new}; fi", None, "without"),
        (f"if a; then {new}; elif [ -f tooling/scripts/new.sh ]; then b; fi", None, "broken"),
        (f"if [ ! -f tooling/scripts/new.sh ]; then b; elif a; then {new}; fi", None, "without"),
        (f"[ -f tooling/scripts/new.sh ] || exit 0\n{new}", None, "without"), (f"[ -f tooling/scripts/new.sh ] || exit 1\n{new}", None, "broken"),
        (f"[ -f tooling/scripts/new.sh ] && echo\n{new}", None, "broken"),
        (f"if [ -f tooling/scripts/new.sh.txt ]; then {new}; fi", None, "broken"),
        # An option the release's copy knows, for this subcommand.
        (old_sh + " wait a 240 --quick", None, "fine"), (old_sh + " wait a --unlisted", None, "fine"), (old_sh + " long a --far", None, "fine"),
        (old_sh + ' "$(a)" --quick', None, "fine"), (old_sh + " wait a; b --new", None, "fine"), (old_sh + " wait a | b --new", None, "fine"),
        (old_sh + " quiet a --quick", None, "broken"), (old_sh + " quiet a --far", None, "broken"), (old_sh + " wait a --new", None, "broken"),
        (old_sh + " wait a --quic", None, "broken"), ('a="$(' + old_sh + ' quiet a --quick)"', None, "broken"),
        ('python3 -I "$GITHUB_WORKSPACE/tooling/scripts/old.sh" quiet \\\n  "$UDID" --quick', None, "broken"),
        ('set -- --unlisted\nset -- "$@" "--new=$a"\n' + old_sh + ' wait "$@"', None, "broken"),
        ('set -- --new\n' + old_sh + " wait a", None, "fine"), ('set -- --unlisted a\n' + old_sh + ' wait "$@"', None, "fine"),
        (f"{old_sh} quiet a --quick || {old_sh} quiet a", None, "without"), (old_sh + " quiet a --quick || true", None, "without"),
        (f"{old_sh} quiet a --quick 2>&1 || {old_sh} quiet a", None, "without"), (f"{old_sh} quiet a --quick ||\n  {old_sh} quiet a", None, "without"),
        (old_sh + " quiet a 2>&1 --quick", None, "broken"), (f"{old_sh} quiet a --quick\n{old_sh} quiet a", None, "broken"),
        (f"{old_sh} quiet a --quick || {old_sh} quiet a --new", None, "broken"), (old_sh + " quiet a --quick || sh b.sh", None, "broken"),
        (f"if [ -f tooling/scripts/old.sh ]; then {old_sh} quiet a --quick; fi", None, "broken"),
    ]:
        assert verdict(run(command, folder)) == want, (want, folder, command)
    one = run(new)
    for steps, job, want in [
        ("      - uses: ./tooling/.github/actions/new\n", "", "broken"),
        ("      - if: hashFiles('tooling/.github/actions/new/action.yml') != ''\n        uses: ./tooling/.github/actions/new\n", "", "without"),
        ("      - run: sh scripts/new.sh\n", "    defaults: { run: { working-directory: tooling } }\n", "broken"),
        ("      - uses: actions/github-script@v8\n        with:\n          script: spawn(['tooling/scripts/new.mjs'])\n", "", "broken"),
        ("      - if: hashFiles('tooling/scripts/new.sh') != ''\n        run: " + new + "\n", "", "without"),
        ("      - if: hashFiles('tooling/scripts/new.sh') == ''\n        run: " + new + "\n", "", "broken"),
        (one + "        continue-on-error: true\n", "", "without"), (one + "        continue-on-error: ${{ inputs.b }}\n", "", "broken"),
        (one, "    continue-on-error: true\n", "without"), (one, "    continue-on-error: ${{ inputs.b }}\n", "broken"),
        ("      - continue-on-error: true\n        run: echo\n" + one, "", "broken"),
        (one, "    permissions: { contents: read, issues: write }\n", "broken"),
    ]:
        assert verdict(steps, job) == want, (want, job, steps)
    assert verdict(one, "    continue-on-error: true\n", needs="    needs:\n      - other\n") == "without"
    # A shared step is judged in each job that has it.
    shared = parse("on: { workflow_call: { inputs: { tooling-ref: { type: string } } } }\njobs:\n  a:\n    continue-on-error: true\n    steps: &all\n"
                   f"      - &one\n        run: {new}\n  b:\n    steps:\n      - *one\n  c:\n    steps: *all\n")
    found = problems("w.yml", shared, old, lambda path: True, lambda path: None, "v1")
    assert len(found[0]) == 2 and len(found[1]) == 1, found
    assert "[ -f ../tooling/scripts/new.sh ]" in problems("w.yml", flow(run("sh ../tooling/scripts/new.sh", "app")), old, lambda path: True, lambda path: None, "v1")[0][0]
    assert problems("w.yml", flow(one), old, lambda path: False, lambda path: "", "v1")[0], "a script main lacks too"

    fits = flow("      - run: echo\n", inputs="      phones: { description: \"The runner's, or # of it\", type: string, default: \"\" }\n    secrets:\n      key: { required: false }\n")

    def count(then, now, name="w.yml"):
        return len(compare(now if now is None else {name: now}, {"w.yml": then}, None, None, "v1")[0])

    def edited(kind, name, **about):
        copy = json.loads(json.dumps(fits))
        part = called(copy)[kind]
        part[name] = {**(part.get(name) or {}), **about}
        return copy

    def lacking(kind, name):
        copy = json.loads(json.dumps(fits))
        del called(copy)[kind][name]
        return copy
    assert count(fits, fits) == count(old, fits) == 0
    assert count(fits, old) == 2, "an input and a secret gone"
    assert count(fits, lacking("inputs", "phones")) == count(fits, lacking("secrets", "key")) == 1
    assert count(fits, lacking("inputs", "tooling-ref")) == 1, "a workflow that no longer takes a tooling-ref is still read"
    assert count(fits, edited("inputs", "phones", type="number")) == count(fits, edited("inputs", "phones", required=True)) == 1
    assert count(fits, edited("inputs", "team", type="string", required=True)) == count(fits, edited("secrets", "key", required=True)) == 1
    assert count(fits, fits, "x.yml") == 1, "a workflow renamed"
    assert count(fits, {**fits, "permissions": {"actions": "read"}}) == 1
    assert count({**fits, "permissions": {"actions": "write"}}, {**fits, "permissions": {"actions": "read"}}) == 0
    assert compare({}, {}, None, None, "v1")[0], "nothing to read"
    RETIRED.update({"w.yml", "w.yml input phones", "w.yml secret key"})
    assert count(fits, old) == count(fits, fits, "x.yml") == 0
    # Every script the real workflows name is one this sees.
    for name in ("feel-phones.yml", "two-phones.yml", "duo-tour.yml", "xray-app.yml"):
        with open(FOLDER + name, encoding="utf-8") as file:
            steps = [step for job in parse(file.read())["jobs"].values() for step in job.get("steps") or []]
        named = {script for step in steps for script in re.findall(r"scripts/[\w-]+\.(?:sh|py|mjs)", shell(step.get("run") or "") + json.dumps(step.get("with")))}
        seen = {script for step in steps for script, *_ in calls(step)}
        assert named and named <= seen, f"{name}: doesn't see {named - seen}"
    print("check-app-workflows: the self-test passed")


if __name__ == "__main__":
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) <= 2:
        check(sys.argv[1] if len(sys.argv) == 2 else newest())
    else:
        raise SystemExit(__doc__)
