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
feel-pages-tell.sh puts on the app's issue, each once. The record only ever grows, so running an old build again undoes nothing.
"""
import argparse, difflib, hashlib, importlib.util, json, os, pathlib, re, shutil, subprocess, sys, tempfile

spec = importlib.util.spec_from_file_location("too_much", pathlib.Path(__file__).resolve().parent / "feel-too-much.py")
too_much = importlib.util.module_from_spec(spec)
spec.loader.exec_module(too_much)

TRY = 240  # seconds for one answer
# For the whole read, inside the job's own limit. A read that fails is halved, down to one picture: with 64 pictures and one that
# never gets an answer, 7 reads run out and 6 others answer. The critic saves nothing until its last read, so stopping it loses them all.
LIMIT = 13 * TRY + 60
MODEL = "claude-opus-5.6"  # it named the line Ari couldn't read 10 times out of 10, and fewer others than the next model (#744)


def norm(text):
    return too_much.plain(too_much.WHEN.sub(" ", str(text))).strip().casefold()


def words(trees):
    """What a page says: its labels, its controls, and what its fields hold or ask for. Not what a web view holds: that is a
    book's words, or a site's."""
    said = set()
    for tree in trees:
        for n in too_much.parse(tree)[0]:
            if n["frame"][3] >= 4 and "Keyboard" not in n["up"] and "WebView" not in n["up"]:
                said |= {norm(text) for text in (n["name"], *n["typed"])}
    return sorted(said - {""})


def key(page, said):
    """A page whose tree has no words is known by its name: a reader sees it once, and nothing here can tell when it changes."""
    return hashlib.sha256("\n".join(said or ["no words", page]).encode()).hexdigest()[:16]


def letters(text):
    """A line without its spaces, marks and numbers, which a reader copies one way or another."""
    shape = re.sub(r"\d+", "0", re.sub(r"\s+", "", too_much.WHEN.sub("", str(text))))
    return re.sub(r"[\W_]+", "", norm(text)) or shape or "a time or a date"


def lines(quote, said, told):
    """What to remember a reader's quote by: the app's own lines it is of, since one reader quotes half a line or skips its middle,
    and the next copies two at once. Half a line can be of several, and then only the untold ones count, each with the words quoted."""
    q, parts = letters(quote), [letters(part) for part in re.split(r"…|\.\.\.", quote) if re.search(r"\w", part)]
    if q in said:
        return {q}
    around = {s for s in said if q in s or (len(parts) > 1 and re.search(".*".join(map(re.escape, parts)), s))}
    if len(around) > 1:
        return {f"{q} in {s}" for s in around - told} or around
    if around:
        return around
    # Lines copied together make up the whole quote. A quote that only holds a short one, as "Only the sender" holds "Send", is another line.
    within, rest = set(), q
    for s in sorted(said, key=len, reverse=True):
        if len(s) > 3 and s in rest:
            within.add(s)
            rest = rest.replace(s, " ")
    if within and len(rest.replace(" ", "")) <= 2:
        return within
    # A slip in copying swaps or drops a letter or two. More letters, or a "not" more or less, is another line.
    nots = lambda text: len(re.findall("not|nt", text))
    return {s for s in difflib.get_close_matches(q, sorted(said), 1, 0.85) if len(q) <= len(s) and nots(q) == nots(s)} or {q}


def gh(*args):
    return subprocess.run(["gh", *args], capture_output=True, text=True)


def earlier(artifact):
    """The newest record a run saved on this branch or on main, never a fork's. None when GitHub won't say."""
    env, empty = os.environ, {"read": [], "told": []}
    listed = gh("api", "-X", "GET", f"repos/{env['GH_REPO']}/actions/artifacts", "-f", f"name={artifact}", "-F", "per_page=100")
    if listed.returncode:
        return None
    # This run's own counts too: an attempt before this one may have saved it.
    saved = [(a["created_at"], a["workflow_run"]["id"]) for a in json.loads(listed.stdout)["artifacts"]
             if not a["expired"] and a["workflow_run"]["head_repository_id"] == a["workflow_run"]["repository_id"]
             and a["workflow_run"]["head_branch"] in (env["BRANCH"], env["MAIN"])]
    if not saved:
        return empty
    run = max(saved)[1]
    with tempfile.TemporaryDirectory() as folder:
        if gh("run", "download", str(run), "--name", artifact, "--dir", folder).returncode:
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
        command = ["node", str(critic), str(flow), "--only", "reader", "--model", MODEL, "--timeout", str(TRY), "--tries", "1", "--out", str(out),
                   "--app", re.sub(r" pages$", "", os.environ["NAME"])]
        for flag in ("PURPOSE", "READER"):
            if os.environ.get(flag, "").strip():
                command += [f"--{flag.lower()}", " ".join(os.environ[flag].split())]
        try:
            # Not GitHub's own token, which can write issues: a model reads pictures and needs nothing else.
            env = {k: v for k, v in os.environ.items() if k not in ("GH_TOKEN", "GITHUB_TOKEN")}
            ran = subprocess.run(command, capture_output=True, text=True, timeout=LIMIT, env=env)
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
    """A reader's own words, with nothing in them that GitHub would turn into a mention, a link, a reference or a tag."""
    text = re.sub(r"&(?=#?\w+;)", "& ", " ".join(str(text).split()))  # GitHub reads &commat; as @
    text = re.sub(r"[@#<>\[\]`*_|]", "", text)
    text = re.sub(r"\w*://\S*|\bwww\.\S*|\b(?=[a-f]*\d)[0-9a-f]{7,40}\b", "…", text, flags=re.I)
    return re.sub(r"\b([A-Z]+)-(\d)", r"\1 \2", text, flags=re.I)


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
    # A shut iPhone Duo's come last: they are for whether the main screen fits it (#736), as in feel-pages-report.sh.
    saved = sorted((f for f in a.folder.glob("feel-pages-*") if (f / "manifest.json").is_file()), key=lambda f: (f.name.endswith("--iPhone-Duo"), f.name))
    if not saved:
        print("**Nobody read this build's words**: it saved no pages.")
        return
    every = too_much.load(saved[0])
    pages = {page: ([t.read_text() for t in trees], pictures) for page, (trees, pictures) in every.items() if pictures}
    says = {page: words(trees) for page, (trees, _) in pages.items()}
    record = earlier(saved[0].name.replace("feel-pages-", "feel-read-", 1))
    if record is None:
        why = "GitHub wouldn't give the record of what has been read"
        print(f"**Nobody read this build's words**: {why}. The next build tries again; if it says the same, the job that calls feel-phones.yml needs `actions: read`.")
        print(f"::warning title=Nobody read this build's words::{why}", file=sys.stderr)
        return
    unread = [page for page in pages if key(page, says[page]) not in record["read"]]
    report, shows, why = ask(pages, a.critic) if unread else (None, {}, "")
    seen = {f for answer in report["reader"] for f in answer["frames"]} if report else set()
    # A long page is saved in parts, each with its own picture.
    blank = [page for page, (trees, pictures) in every.items() if len(pictures) < max(1, len(trees))]
    done = [page for page in unread if report and page not in blank and all(f in seen for f, of in shows.items() if of == page)]
    left = [page for page in unread if page not in done and page not in blank]
    some = {of for f, of in shows.items() if f in seen}  # with a page in both this and `blank` or `left`, only a part of it was read
    whose = lambda pages: ", ".join(too_much.quote(page) + (" (only a part of it was read)" if page in some else "") for page in pages)

    said, told = {page: {letters(line) for line in says[page]} for page in pages}, set(record["told"])
    new = []
    # A line on a page that was read before counts as well: the last reader may have passed over it.
    for q in (q for answer in report["reader"] for q in answer["confusing"] if q["stopped"]) if report else ():
        of = lines(q["quote"], set().union(*(said[shows[f]] for f in q["frames"] if f in shows)), told)
        if not of <= told:
            new.append(q)
            told |= of
    a.record.parent.mkdir(parents=True, exist_ok=True)
    a.record.write_text(json.dumps({"read": sorted({*record["read"], *(key(page, says[page]) for page in done)}), "told": sorted(told)}, indent=1))

    if blank:
        print("**Nobody could read " + whose(blank) + "**: a picture of it is missing.\n")
    if left:
        print(f"**Nobody read the words on {'these pages' if len(left) > 1 else 'this page'}**: " + whose(left) + f". The reader couldn't run: {why}. The next build tries again.\n")
        print(f"::warning title=Nobody read this build's words::{len(left)} pages: {why}", file=sys.stderr)
    if pages and not unread:
        print("Every label on " + ("the other pages" if blank else "these pages") + " is as a fresh reader last read it, so nobody read them again. Nothing here can tell whether words that are only in a picture changed.")
    if report and report["reader"]:
        # A read that failed was halved, so nobody may have had every page in front of them.
        for answer in report["reader"]:
            had = list(dict.fromkeys(shows[f] for f in answer["frames"]))
            print(f"A model that had never seen the app read {'one page' if len(had) == 1 else f'these {len(had)} pages in order'}: " + ", ".join(("part of " if page in blank or page in left else "") + too_much.quote(page) for page in had) + ".\n")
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
