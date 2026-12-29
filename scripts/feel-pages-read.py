#!/usr/bin/env python3
"""Has somebody who never saw the app read what this build says? One fresh reader, for a run's summary (#744). It blocks nothing.

    python3 -I scripts/feel-pages-read.py <folder> --critic <ouro-ui>/feel/critic/critic.mts --record <file> [--grew <file>]

<folder> holds the saved pages, as feel-pages-report.sh takes them. The reader is Ouro Feel's critic with `--only reader`: a
model that gets the pictures, the app's name and purpose (PURPOSE) and who holds the phone (READER), and nothing about what
to look for. It reads every page in one go, since a line can make sense only after the page before it, and is asked only
when some page's words haven't been read.

What has been read is kept in --record, which the workflow saves as the artifact feel-read-<app>--<phone>; the newest one an
earlier run saved on this branch or on main is where this one starts. Comparing with the last build alone would leave a
build's words unread for good whenever its reader couldn't run. The lines that stopped the reader go in --grew, which
feel-pages-tell.sh puts on the app's issue, each once for as long as the app still says it.
"""
import argparse, hashlib, importlib.util, json, os, pathlib, re, shutil, subprocess, sys, tempfile

spec = importlib.util.spec_from_file_location("too_much", pathlib.Path(__file__).resolve().parent / "feel-too-much.py")
too_much = importlib.util.module_from_spec(spec)
spec.loader.exec_module(too_much)

LIMIT = 14 * 60  # seconds for the whole read, inside the job's own limit
MODEL = "claude-opus-5.6"  # it named the line Ari couldn't read 10 times out of 10, and fewer others than the next model (#744)


def norm(text):
    return too_much.plain(too_much.WHEN.sub(" ", str(text))).strip().casefold()


def words(trees):
    """What a page says, in its labels and on its controls. Not what a web view holds: that is a book's words, or a site's."""
    said = set()
    for tree in trees:
        for n in too_much.parse(tree)[0]:
            if n["name"] and n["frame"][3] >= 4 and "Keyboard" not in n["up"] and "WebView" not in n["up"]:
                said.add(norm(n["name"]))
    return sorted(said - {""})


def key(said):
    return hashlib.sha256("\n".join(said).encode()).hexdigest()[:16]


def gh(*args):
    return subprocess.run(["gh", *args], capture_output=True, text=True)


def earlier(artifact):
    """The newest record an earlier run saved on this branch or on main, never a fork's. None when GitHub won't say."""
    env, empty = os.environ, {"read": [], "told": []}
    listed = gh("api", "-X", "GET", f"repos/{env['GH_REPO']}/actions/artifacts", "-f", f"name={artifact}", "-F", "per_page=100")
    if listed.returncode:
        return None
    runs = sorted({a["workflow_run"]["id"] for a in json.loads(listed.stdout)["artifacts"]
                   if not a["expired"] and a["workflow_run"]["id"] < int(env["RUN_ID"])
                   and a["workflow_run"]["head_repository_id"] == a["workflow_run"]["repository_id"]
                   and a["workflow_run"]["head_branch"] in (env["BRANCH"], env["MAIN"])}, reverse=True)
    if not runs:
        return empty
    with tempfile.TemporaryDirectory() as folder:
        if gh("run", "download", str(runs[0]), "--name", artifact, "--dir", folder).returncode:
            return None
        try:
            return empty | json.loads((pathlib.Path(folder) / "read.json").read_text())
        except (OSError, ValueError):
            return None


def ask(pages, critic):
    """The reader's report, the page each picture is of, and why there is no report."""
    if not os.environ.get("COPILOT_GITHUB_TOKEN"):
        return None, {}, "the job that calls feel-phones.yml passes no `COPILOT_GITHUB_TOKEN`"
    if not critic.is_file():
        return None, {}, "the reader couldn't be fetched"
    with tempfile.TemporaryDirectory() as work:
        flow, out, shows = pathlib.Path(work, "app"), pathlib.Path(work, "out"), []
        flow.mkdir()
        for page, (_, pictures) in pages.items():
            for picture in pictures:
                shows.append(page)
                shutil.copy(picture, flow / f"{len(shows):03d}.png")
        command = ["node", str(critic), str(flow), "--only", "reader", "--model", MODEL, "--timeout", "300", "--tries", "2", "--out", str(out),
                   "--app", re.sub(r" pages$", "", os.environ["NAME"])]
        for flag in ("PURPOSE", "READER"):
            if os.environ.get(flag, "").strip():
                command += [f"--{flag.lower()}", " ".join(os.environ[flag].split())]
        try:
            ran = subprocess.run(command, capture_output=True, text=True, timeout=LIMIT)
        except (OSError, subprocess.TimeoutExpired) as e:
            return None, {}, "it took too long" if isinstance(e, subprocess.TimeoutExpired) else "Node.js isn't here"
        print(ran.stdout, ran.stderr, file=sys.stderr)
        try:
            report = json.loads((out / "reader-report.json").read_text())
        except (OSError, ValueError):
            return None, {}, "it stopped before it answered (the log says why)"
    # Pictures are numbered from 1 in the order they were given, so a frame's id says which one it is.
    ids = [f["id"] for f in report["frames"]]
    if len(ids) != len(shows):
        return None, {}, "it wasn't shown every picture"
    return report, dict(zip(ids, shows)), tidy(report["errors"][0]["error"]) if report["errors"] else ""


def tidy(text):
    """A reader's own words, with nothing in them that GitHub would turn into a mention, a link or a tag."""
    return re.sub(r"[@#<>\[\]`*_|]", "", " ".join(str(text).split()))


def same(a, b):
    """Whether two quotes are one line: a reader may quote more or less of it. A word or two in a longer line is another."""
    short, long = sorted((a, b), key=len)
    return short == long or len(short.split()) > 2 and short in long


def listed(lines, shows):
    where = lambda q: ", ".join(map(too_much.quote, dict.fromkeys(shows[f] for f in q["frames"] if f in shows)))
    return "\n".join(f"- On {where(q)}: {too_much.quote(q['quote'])} {tidy(q['why'])}" for q in lines)


def main(argv):
    p = argparse.ArgumentParser()
    p.add_argument("folder", type=pathlib.Path)
    p.add_argument("--critic", type=pathlib.Path, required=True)
    p.add_argument("--record", type=pathlib.Path, required=True)
    p.add_argument("--grew", type=pathlib.Path)
    a = p.parse_args(argv)
    print("## Would somebody new know what it says?\n")
    saved = sorted(f for f in a.folder.glob("feel-pages-*") if (f / "manifest.json").is_file())
    if not saved:
        print("**Nobody read this build's words**: it saved no pages.")
        return
    pages = {page: ([t.read_text() for t in trees], pictures) for page, (trees, pictures) in too_much.load(saved[0]).items() if pictures}
    says = {page: words(trees) for page, (trees, _) in pages.items()}
    record = earlier(saved[0].name.replace("feel-pages-", "feel-read-", 1))
    if record is None:
        print("**Nobody read this build's words**: GitHub wouldn't give the record of what has been read, so the next build reads them.")
        print("::warning title=Nobody read this build's words::GitHub wouldn't give the record of what has been read", file=sys.stderr)
        return
    unread = [page for page in pages if says[page] and key(says[page]) not in record["read"]]
    report, shows, why = ask(pages, a.critic) if unread else (None, {}, "")
    seen = {f for answer in report["reader"] for f in answer["frames"]} if report else set()
    done = [page for page in unread if report and all(f in seen for f, of in shows.items() if of == page)]
    left = [page for page in unread if page not in done]

    # Only what is still in the app is kept, so a line that was taken out and comes back is told again. Half a run can't say what's gone.
    whole, now = not (saved[0] / "partial").exists(), {key(said) for said in says.values()}
    said = "\n".join(line for page in says.values() for line in page)
    told = [q for q in record["told"] if not whole or q in said]
    new = []
    for q in (q for answer in report["reader"] for q in answer["confusing"] if q["stopped"]) if report else ():
        line = norm(q["quote"]).strip("“”\"'")
        if {shows.get(f) for f in q["frames"]} & set(done) and line and not any(same(line, old) for old in told):
            new.append(q)
            told.append(line)
    a.record.parent.mkdir(parents=True, exist_ok=True)
    a.record.write_text(json.dumps({"read": sorted({k for k in record["read"] if not whole or k in now} | {key(says[page]) for page in done}), "told": told}, indent=1))

    if left:
        print(f"**Nobody read the words on {'these pages' if len(left) > 1 else 'this page'}**: " + ", ".join(map(too_much.quote, left)) + f". The reader couldn't run: {why}. The next build tries again.\n")
        print(f"::warning title=Nobody read this build's words::{len(left)} pages: {why}", file=sys.stderr)
    if not unread:
        print("Every page's words are as a fresh reader last read them, so nobody read them again.")
    if done:
        print("A model that had never seen the app read " + ", ".join(map(too_much.quote, done)) + f", with the {len(pages)} saved pages in order.\n")
        print("**These lines stopped it,** and weren't told before:\n\n" + listed(new, shows) if new else "No line that wasn't told before stopped it.")
        for title, name in (("Everything else that was unclear, on any page", "confusing"), ("What it would take out", "unnecessary"), ("What is only true for now", "forNow"), ("What it still wanted to know", "questions")):
            rest = [q for answer in report["reader"] for q in answer[name] if q not in new]
            if rest:
                shown = "\n".join(f"- {tidy(q)}" for q in rest) if name == "questions" else listed(rest, shows)
                print(f"\n<details><summary>{title} ({len(rest)})</summary>\n\n{shown}\n\n</details>")
    if a.grew and new:
        with a.grew.open("a") as f:
            f.write("\n**Somebody who had never seen the app couldn't make sense of these lines.** Say each so they would, or take it out:\n\n" + listed(new, shows) + "\n")


if __name__ == "__main__":
    main(sys.argv[1:])
