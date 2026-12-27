#!/usr/bin/env python3
"""A stranger says back what a screen means: a report for whoever is building it. It blocks nothing.

    python3 scripts/feel-say-back.py screens.json > report.md
    python3 scripts/feel-say-back.py --selftest

screens.json lists the screens whose words are new or changed, and what each is for, written before any reader sees it:

    [{"name": "Kitchen", "picture": "kitchen.png", "for": ["It shows what you can cook with what you have."]}]

Each reader is a fresh model given only the picture. The weak one reads three times and its answers are compared with what
the screen is for; the strong one reads once and is asked only which words it had to guess at. It needs the `claude`
command, signed in. What the trial showed, and what it can't tell you: docs/ouro-feel/taste-rubric.md, "Before the build
goes out".
"""
import base64, json, pathlib, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

WEAK, STRONG, READS = "haiku", "opus", 3
READ = """This is a screenshot of an app you have never seen. You are the person holding the phone. Nobody has told you anything about it.
In plain words:
- means: what is this screen telling you or asking you? Say what each sentence on it means as if explaining it to a friend, not by repeating its words.
- would_do: what would you do next, and what do you expect to happen?
- lost: quote each piece of wording whose meaning you had to guess or could not work out, and say what you were unsure of. Leave it empty if there was none.
Answer with JSON only: {"means": "...", "would_do": "...", "lost": [{"words": "...", "unsure": "..."}]}"""
JUDGE = """Someone who had never seen an app was shown one screen and said what it means. Below is what the screen is for, as facts a person should come away with, then what they said.
For each fact decide: "right" (they said it, in any words), "wrong" (they said something that contradicts it, or took it to be about something else), or "missing" (they did not say it). Do not give credit for repeating the screen's own words without showing what they mean. In "said", put what they took it to mean, in one short sentence.
Answer with JSON only: {"facts": [{"fact": 1, "verdict": "right|wrong|missing", "said": "..."}]}

FACTS
%s

WHAT THEY SAID
%s"""


def ask(model, text, *pictures):
    content = []
    for picture in pictures:
        data = base64.b64encode(pathlib.Path(picture).read_bytes()).decode()
        kind = "image/jpeg" if str(picture).lower().endswith((".jpg", ".jpeg")) else "image/png"
        content.append({"type": "image", "source": {"type": "base64", "media_type": kind, "data": data}})
    content.append({"type": "text", "text": text})
    message = json.dumps({"type": "user", "message": {"role": "user", "content": content}})
    with tempfile.TemporaryDirectory() as empty:  # so it reads no project's instructions
        run = subprocess.run(["claude", "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--tools", "",
                              "--safe-mode", "--no-session-persistence", "--strict-mcp-config", "--system-prompt", "You answer exactly what is asked.",
                              "--model", model], input=message, capture_output=True, text=True, cwd=empty)
    for line in run.stdout.splitlines():
        try:
            said = json.loads(line)
            if said.get("type") == "result" and not said.get("is_error"):
                return json.loads(re.search(r"\{.*\}", said["result"], re.S).group(0))
        except (ValueError, AttributeError):
            continue
    raise SystemExit(f"feel-say-back: {model} gave no answer: {(run.stdout + run.stderr)[-300:]}")


def read(screen, folder, ask=ask):
    picture = folder / screen["picture"]
    facts = "\n".join(f"{n}. {fact}" for n, fact in enumerate(screen["for"], 1))

    def weak(_):
        said = ask(WEAK, READ, picture)
        return ask(STRONG, JUDGE % (facts, json.dumps({k: said.get(k) for k in ("means", "would_do")}, ensure_ascii=False)))["facts"]
    with ThreadPoolExecutor(READS + 1) as pool:
        strong, verdicts = pool.submit(ask, STRONG, READ, picture), list(pool.map(weak, range(READS)))
        return {"screen": screen, "verdicts": verdicts, "guessed": strong.result().get("lost", [])}


def report(results):
    out = ["# What a stranger made of it", "", "Each reader saw only the picture. This report is for whoever is building the screen; it blocks nothing.", ""]
    for r in results:
        screen = r["screen"]
        out += [f"## {screen['name']}", "", "| What it is for | What the weak reader got wrong |", "|---|---|"]
        for n, fact in enumerate(screen["for"], 1):
            off = [v for facts in r["verdicts"] for v in facts if v["fact"] == n and v["verdict"] != "right"]
            says = "; ".join(dict.fromkeys("never said it" if v["verdict"] == "missing" else v.get("said", "").rstrip(". ") for v in off))
            out.append(f"| {cell(fact)} | " + (f"{len(off)} of {len(r['verdicts'])}: {cell(says)}" if off else "—") + " |")
        out += ["", "Words the strong reader had to guess at:" + ("" if r["guessed"] else " none.")]
        out += [f"- “{cell(g['words'])}”: {cell(g['unsure'])}" for g in r["guessed"]]
        out += ["", "**Your answer, before the build goes out** (what you changed, or why you left it):", ""]
    return "\n".join(out)


def cell(text):
    return " ".join(str(text).split()).replace("|", "\\|")


def load(path):
    screens = json.loads(pathlib.Path(path).read_text())
    for screen in screens:
        if not screen.get("for"):
            raise SystemExit(f"feel-say-back: say what \"{screen.get('name')}\" is for before anybody reads it")
    return screens


def selftest():
    def fake(model, text, picture=None):
        if picture is None:
            return {"facts": [{"fact": 1, "verdict": "right", "said": ""}, {"fact": 2, "verdict": "wrong", "said": "a real | toilet"}]}
        return {"means": "", "would_do": "", "lost": [{"words": "loo", "unsure": "a place?"}] if model == STRONG else []}
    text = report([read({"name": "News", "picture": "x.png", "for": ["It is news.", "The loo is a picture."]}, pathlib.Path("."), fake)])
    assert "| It is news. | — |" in text, text
    assert "| The loo is a picture. | 3 of 3: a real \\| toilet |" in text, text
    assert "- “loo”: a place?" in text and "**Your answer" in text, text
    with tempfile.TemporaryDirectory() as folder:
        path = pathlib.Path(folder) / "s.json"
        path.write_text('[{"name": "News", "picture": "x.png"}]')
        try:
            load(path)
        except SystemExit as said:
            assert "before anybody reads it" in str(said)
        else:
            raise AssertionError("a screen with no purpose was read")
    print("feel-say-back: self-test passed")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        print(report([read(screen, pathlib.Path(sys.argv[1]).parent) for screen in load(sys.argv[1])]))
    else:
        raise SystemExit(__doc__)
