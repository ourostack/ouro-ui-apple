"""Fails on a pushed page that reads an environment value itself, which can freeze an app as the page opens (#682).

    python3 -I scripts/pushed-pages.py <the app's folder>
    python3 -I scripts/pushed-pages.py --selftest

It reads the Swift source for what each `navigationDestination` and `NavigationLink` pushes, through the app's own functions and
properties that make a page. A page that is one of the app's views and has an `@Environment(\\.…)` of its own is named, with the
push. A page made inside another of the app's views, or in `OuroPushedPage`, is fine. It can't follow a page that arrives as a
closure or that another package makes.
"""
import os
import re
import sys
import tempfile

SKIP = {".build", ".git", "build", "Build", "DerivedData", "Pods", "Carthage", "SourcePackages", "node_modules"}
READ = re.compile(r"@Environment\(\s*(\\\s*(?:EnvironmentValues)?\.\w+)")
VIEW = re.compile(r"\bstruct\s+(\w+)\s*(?:<[^{]*?>)?\s*:\s*([^{]*?)\{")
# What SwiftUI lays its content out in, so what is inside is what is pushed.
HOLDERS = {"Group", "VStack", "HStack", "ZStack", "LazyVStack", "LazyHStack", "ScrollView", "AnyView", "ViewThatFits", "List", "Form", "Section",
           "GeometryReader", "ScrollViewReader", "ForEach"}
MAKER = re.compile(r"\b(?:func\s+(\w+)\s*(?:<[^({]*>)?\s*\(|var\s+(\w+)\s*:\s*some\s+View\s*\{)")
PUSH = re.compile(r"\.navigationDestination\s*\(|\bNavigationLink\b\s*(?=[({])")


def code(text):
    """The source with its comments and the words in its strings blanked, places kept."""
    return re.sub(r'//[^\n]*|/\*.*?\*/|"""(?:.*?)"""|"(?:\\.|[^"\\\n])*"', lambda m: re.sub(r"[^\n]", " ", m.group()), text, flags=re.S)


def close(text, at):
    """The place just after the bracket that closes the one at `at`."""
    depth = 0
    for i in range(at, len(text)):
        depth += (text[i] in "([{") - (text[i] in ")]}")
        if depth == 0:
            return i + 1
    return len(text)


def own(text, start, end):
    """What a type declares itself: its body without what is inside its members' braces."""
    out, i = [], start
    while i < end:
        if text[i] == "{":
            i = close(text, i)
        else:
            out.append(text[i])
            i += 1
    return "".join(out)


def space(text, at):
    while at < len(text) and text[at].isspace():
        at += 1
    return at


def call(text, at):
    """The parts of a call whose name ends at `at`: its arguments, its closures by label, and where it ends."""
    arguments, closures, at = "", [], space(text, at)
    if at < len(text) and text[at] == "(":
        end = close(text, at)
        arguments, at = text[at + 1:end - 1], end
    label, after = "", space(text, at)
    while after < len(text) and text[after] == "{":
        end = close(text, after)
        closures.append((label, text[after + 1:end - 1], after + 1))
        at, after = end, space(text, end)
        more = re.compile(r"(\w+)\s*:\s*(?=\{)").match(text, after)
        if not more:
            break
        label, after = more.group(1), more.end()
    return arguments, closures, at


class App:
    def __init__(self, root):
        self.files, self.reads, self.views, self.makers = {}, {}, set(), {}
        for folder, folders, files in os.walk(root):
            folders[:] = sorted(f for f in folders if f not in SKIP)
            for name in sorted(files):
                where = os.path.relpath(os.path.join(folder, name), root)
                if name.endswith(".swift") and not re.search(r"Tests?/", where):
                    with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as f:
                        self.files[where] = code(f.read())
        for where, text in self.files.items():
            for m in VIEW.finditer(text):
                if not re.search(r"\bView\b", m.group(2)):
                    continue
                self.views.add(m.group(1))
                found = READ.findall(own(text, m.end(), close(text, m.end() - 1) - 1))
                if found:
                    self.reads[m.group(1)] = (found, f"{where}:{text.count(chr(10), 0, m.start()) + 1}")
            for m in MAKER.finditer(text):
                at = m.end() - 1
                if m.group(1):
                    at = close(text, at)
                    result = re.compile(r"\s*(?:async\s*)?(?:throws\s*)?->\s*some\s+View\s*(?:where[^{]*)?(?=\{)").match(text, at)
                    if not result:
                        continue
                    at = result.end()
                self.makers.setdefault((where, m.group(1) or m.group(2)), []).append(text[at + 1:close(text, at) - 1])

    def pages(self, where, text, seen):
        """The app's views that `text`, a builder, makes itself."""
        found, i = [], 0
        name = re.compile(r"(?<![\w.$])(?:self\s*\.\s*)?(\w+)(?:\s*<[^>(){}\n]*>)?")
        while i < len(text):
            m = name.search(text, i)
            if not m:
                break
            word, i = m.group(1), m.end()
            after = space(text, i)
            called = after < len(text) and text[after] in "({"
            if word in ("let", "var"):
                # A name of its own, then what it is, which is read like the rest.
                own_name = name.search(text, i)
                i = own_name.end() if own_name else i
            elif word in ("if", "switch", "for", "while", "guard"):
                # Its condition makes no page.
                brace = re.compile(r"[^{]*").match(text, i).end()
                i = brace + 1
            elif word in self.views and called:
                found.append(word)
                i = self.past(text, call(text, i)[2])
            elif word in HOLDERS and called:
                arguments, closures, end = call(text, i)
                for inside in ([arguments] if word == "AnyView" else []) + [c[1] for c in closures]:
                    found += self.pages(where, inside, seen)
                i = self.past(text, end)
            elif (where, word) in self.makers:
                if (where, word) not in seen:
                    for made in self.makers[(where, word)]:
                        found += self.pages(where, made, seen | {(where, word)})
                i = self.past(text, call(text, i)[2] if called else i)
            elif called and word not in ("else", "do", "in", "return", "case", "default"):
                i = self.past(text, call(text, i)[2])
        return found

    @staticmethod
    def past(text, at):
        """After the modifiers that follow: what a sheet or a toolbar holds isn't the page."""
        while True:
            m = re.compile(r"\s*\.\s*\w+").match(text, at)
            if not m:
                return at
            at = call(text, m.end())[2]

    def pushes(self):
        """Each push, as its place and the builder of what it pushes."""
        for where, text in self.files.items():
            for m in PUSH.finditer(text):
                place = f"{where}:{text.count(chr(10), 0, m.start()) + 1}"
                name_end = m.end() - 1 if m.group().startswith(".") else m.end()
                arguments, closures, _ = call(text, name_end)
                given = re.search(r"\bdestination\s*:\s*", arguments)
                labels = [c[0] for c in closures]
                if given:
                    rest = arguments[given.end():]
                    yield place, where, rest[1:close(rest, 0) - 1] if rest.startswith("{") else re.sub(r",\s*\w+\s*:.*", "", rest, flags=re.S)
                elif "destination" in labels:
                    yield place, where, closures[labels.index("destination")][1]
                elif closures and not re.search(r"\bvalue\s*:", arguments):
                    yield place, where, re.sub(r"\A\s*(?:\[[^\]]*\]\s*)?(?:\([^)]*\)|[\w,\s]+)\s+in\b", "", closures[0][1])

    def faults(self):
        """Each push of a page that reads the environment itself, with those pages."""
        for place, where, builder in self.pushes():
            pages = [page for page in dict.fromkeys(self.pages(where, builder, frozenset())) if page in self.reads]
            if pages:
                yield place, pages


def report(root):
    app = App(root)
    faults = list(app.faults())
    for place, pages in faults:
        file, line = place.rsplit(":", 1)
        named = "; ".join(f"{page} ({app.reads[page][1]}) reads {', '.join(app.reads[page][0])}" for page in pages)
        print(f"::error file={file},line={line},title=A page pushed here can freeze as it opens::Make it in OuroPushedPage {{ … }}, "
              f"because a pushed page that reads the environment itself can be rebuilt without end on iOS 27. {named}.")
    print(f"{len(list(app.pushes()))} pushes read, {len(faults)} that can freeze as they open.")
    return faults


def selftest():
    page = "struct Page: View {\n  @Environment(\\.dismiss) private var dismiss\n  var body: some View { Text(\"\") }\n}\n"
    calm = ("struct Calm: View {\n  @Environment(AppModel.self) private var app\n  // @Environment(\\.dismiss) var dismiss\n"
            "  var body: some View { Inner() }\n  struct Inner: View { @Environment(\\.dismiss) var d; var body: some View { Text(\"\") } }\n}\n")
    box = "struct Box<P: View>: View { let page: () -> P; var body: some View { page() } }\n"

    def told(*texts, name="App/A.swift"):
        with tempfile.TemporaryDirectory() as root:
            for i, text in enumerate(texts):
                path = os.path.join(root, name.replace("A.swift", f"A{i}.swift"))
                os.makedirs(os.path.dirname(path), exist_ok=True)
                with open(path, "w") as f:
                    f.write(text)
            app = App(root)
            return [(place, page, app.reads[page][0]) for place, pages in app.faults() for page in pages]

    def home(push, more=""):
        return f"struct Home: View {{\n  var body: some View {{\n    NavigationStack {{ Root()\n{push}\n    }}\n  }}\n{more}\n}}\n"
    hit = [("App/A0.swift:4", "Page", ["\\.dismiss"])]
    for push in (".navigationDestination(isPresented: $on) { Page() }",
                 ".navigationDestination(for: Mac.ID.self) { id in Page(id) }",
                 ".navigationDestination(item: $item) { [app] (id: Int) in if let mac = app.mac(id) { Page(mac).navigationTitle(mac.name) } else { Text(\"\") } }",
                 ".navigationDestination(for: Int.self, destination: { id in Page() })",
                 ".navigationDestination(for: Int.self) { id in VStack(spacing: 0) { Page(); Calm() }.padding() }",
                 "NavigationLink { Page() } label: { Text(\"Go\") }", "NavigationLink(\"Go\") { Page() }",
                 "NavigationLink(destination: Page(a, b: 1)) { Text(\"Go\") }", "NavigationLink(\"Go\", destination: Page())"):
        assert told(home(push), page, calm) == hit, (push, told(home(push), page, calm))
    for push in (".navigationDestination(isPresented: $on) { Calm() }", ".navigationDestination(isPresented: $on) { OuroPushedPage { Page() } }",
                 ".navigationDestination(isPresented: $on) { Box { Page() } }", ".navigationDestination(isPresented: $on) { Calm().sheet { Page() } }",
                 "NavigationLink { Calm() } label: { Page() }", "NavigationLink(value: 1) { Page() }", "// .navigationDestination(for: Int.self) { _ in Page() }",
                 ".sheet(isPresented: $on) { Page() }", ".navigationDestination(isPresented: $on) { Calm(\"Page()\") }"):
        assert told(home(push), page, calm, box) == [], push
    through = home(".navigationDestination(for: Route.self) { route in page(for: route).padding() }",
                   "  @ViewBuilder private func page(for route: Route) -> some View {\n    switch route { case .a(let id): Calm(id)\n    case .b: self.other }\n  }\n"
                   "  private var other: some View { let kept = Page(); return kept }")
    assert told(through, page, calm) == hit, told(through, page, calm)
    assert told(home(".navigationDestination(for: Route.self) { _ in loop() }", "  func loop() -> some View { loop() }"), page) == []
    assert told(home(".navigationDestination(isPresented: $on) { Page() }"), page, name="AppUITests/A.swift") == []
    print("pushed-pages selftest: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        sys.exit(bool(report(sys.argv[1])))
    else:
        sys.exit(__doc__)
