"""Lists the shapes an app draws itself that no test hands to Ouro Feel's outline check (`FeelOutline.check`).

    python3 -I scripts/feel-shapes.py <the app's folder>
    python3 -I scripts/feel-shapes.py --selftest

The outline check reads only the paths a test gives it, so a shape nobody gave it would pass unseen. This reads the
Swift source and names each one, as Markdown for a job's summary. It never fails a run. A shape counts as handed over
when a file that calls `FeelOutline.check` also makes one, as in `Teardrop()`. A path built outside a `Shape` can't be
handed over until it is one, so it is listed by its place.
"""
import os
import re
import sys
import tempfile

SKIP = {".build", ".git", "build", "Build", "DerivedData", "Pods", "Carthage", "SourcePackages", "node_modules", "scripts"}
TYPE = re.compile(r"\b(?:struct|class|extension)\s+(\w+)(?:<[^{]*?>)?\s*:\s*([^{]*)\{")
PATH = re.compile(r"=\s*(?:Path|CGMutablePath|UIBezierPath|NSBezierPath)\(\)|\bPath\s*\{\s*\w+\s+in\b")


def code(text):
    """The source with its comments blanked, line numbers kept."""
    return re.sub(r"//[^\n]*|/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group()), text, flags=re.S)


def body(text, brace):
    depth = 0
    for i in range(brace, len(text)):
        depth += {"{": 1, "}": -1}.get(text[i], 0)
        if depth == 0:
            return i
    return len(text)


def read(root):
    shapes, loose, made = {}, [], set()
    for folder, folders, files in os.walk(root):
        folders[:] = sorted(f for f in folders if f not in SKIP)
        for name in sorted(files):
            if not name.endswith(".swift"):
                continue
            path = os.path.join(folder, name)
            with open(path, encoding="utf-8", errors="replace") as f:
                text = code(f.read())
            if "FeelOutline.check" in text:
                made |= set(re.findall(r"\b([A-Z]\w*)\s*\(", text))
            where = os.path.relpath(path, root)
            if re.search(r"Tests?/", where):
                continue
            inside = []
            for m in TYPE.finditer(text):
                if re.search(r"\b(?:Insettable)?Shape\b", m.group(2)):
                    inside.append((m.start(), body(text, m.end() - 1)))
                    shapes.setdefault(m.group(1), f"{where}:{text.count(chr(10), 0, m.start()) + 1}")
            loose += [f"{where}:{text.count(chr(10), 0, m.start()) + 1}" for m in PATH.finditer(text)
                      if not any(a <= m.start() < b for a, b in inside)]
    return shapes, loose, made


def report(root):
    shapes, loose, made = read(root)
    unchecked = {n: at for n, at in shapes.items() if n not in made}
    if not shapes and not loose:
        return ""
    lines = [f"**Shapes drawn by the app:** {len(shapes) - len(unchecked)} of {len(shapes)} handed to `FeelOutline.check`."]
    if unchecked:
        lines += ["", "Never checked for a bend that looks like a mistake:", ""] + [f"- `{n}` ({at})" for n, at in sorted(unchecked.items())]
    if loose:
        lines += ["", "Drawn outside a `Shape`, so a test can't hand them over. Look at each at full size:", ""] + [f"- {at}" for at in loose]
    return "\n".join(lines) + "\n"


def selftest():
    with tempfile.TemporaryDirectory() as root:
        def write(name, text):
            os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
            with open(os.path.join(root, name), "w") as f:
                f.write(text)
        write("App/A.swift", "struct Drop: Shape {\n  func path(in r: CGRect) -> Path { var p = Path()\n return p }\n}\n"
                             "private struct Tail: InsettableShape, Animatable {\n}\n// struct Old: Shape {\nstruct Pal: View {\n  let shape: Shape\n}\n")
        write("App/B.swift", "struct Poo: View {\n  var body: some View { Canvas { c, s in\n    var cracks = Path()\n  } }\n}\n")
        write("App/.build/C.swift", "struct Built: Shape {\n}\n")
        write("AppTests/T.swift", "struct Fake: Shape {\n}\nlet r = FeelOutline.check(Drop().path(in: .zero).cgPath, named: \"Drop\")\n")
        got = report(root)
        want = ("**Shapes drawn by the app:** 1 of 2 handed to `FeelOutline.check`.\n\nNever checked for a bend that looks like a mistake:\n\n"
                "- `Tail` (App/A.swift:5)\n\nDrawn outside a `Shape`, so a test can't hand them over. Look at each at full size:\n\n- App/B.swift:3\n")
        assert got == want, got
        write("Plain/D.swift", "struct Row: View {\n}\n")
        assert report(os.path.join(root, "Plain")) == ""
    print("feel-shapes selftest: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        print(report(sys.argv[1]), end="")
    else:
        sys.exit(__doc__)
