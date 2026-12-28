"""Fails on a pushed page that reads an environment value itself, which can freeze an app as the page opens (#682).

    python3 -I scripts/pushed-pages.py <the app's folder>
    python3 -I scripts/pushed-pages.py --selftest

It reads the Swift source for what each `navigationDestination` and `NavigationLink` pushes, through the app's own functions and
properties that make a page. A page that is one of the app's views and has an `@Environment`, an `@OuroKeptState` or
a `@ScaledMetric` of its own is named, with the push. A page made inside another of the app's views, or in `OuroPushedPage`, is
fine.

It passes what it can't follow: a page that arrives as a closure or a stored value, one that another package makes, one made by a
function whose result is a type's own name (`-> Page`) or of a name that several types share when it is called on a value
(`route.view`), one an operator or a macro makes, one that is a `View` only by an extension, one that reads through another property
wrapper, and a `UINavigationController`. When two views or two functions of one name could be meant and only one can freeze, it
passes too. It leaves out rows in a list, code for another system than iOS, and previews.
"""
import collections
import os
import re
import sys
import tempfile

SKIP = {".build", ".git", "build", "Build", "DerivedData", "Pods", "Carthage", "SourcePackages", "node_modules"}
# `@OuroKeptState` and `@ScaledMetric` read the environment inside, and froze a pushed page the same way.
READ = re.compile(r"@(?:\w+\.)?(?:Environment\s*\(\s*|(?=(?:OuroKeptState|ScaledMetric)\b))(\\\s*(?:EnvironmentValues)?\.\w+|[\w.]+)")
VIEW = re.compile(r"\bstruct\s+(\w+)\s*(?:<[^{]*?>)?\s*:\s*([^{]*?)\{")
# What SwiftUI lays its content out in, so what is inside is what is pushed.
HOLDERS = {"Group", "VStack", "HStack", "ZStack", "ScrollView", "AnyView", "ViewThatFits", "GeometryReader", "ScrollViewReader"}
MAKER = re.compile(r"\b(?:func\s+(\w+)\s*(?:<[^({]*>)?\s*\(|var\s+(\w+)\s*:\s*(?:some\s+View|AnyView)\s*\{)")
MARK = re.compile(r'//|/\*|#*"')
BRACKET = re.compile(r"[](){}[]")
STRING = re.compile(r'(#*)("""|")')
RESULT = re.compile(r"\s*(?:async\s*)?(?:throws\s*)?->\s*(?:some\s+View|AnyView)\s*(?:where[^{]*)?(?=\{)")
TYPE = re.compile(r"\b(?:struct|class|enum|actor|protocol|extension)\s+(?:\w+\s*\.\s*)*(\w+)[^{}()]*\{")
PREVIEW = re.compile(r"#Preview\b|\bstruct\s+\w+\s*:[^{]*\bPreviewProvider\b[^{]*(?=\{)")
CONDITION = re.compile(r"\s*#(if|elseif|else|endif)\b\s*(.*?)\s*$")
HEADER = re.compile(r"\A\s*(?:\[[^\]]*\]\s*)?(?:\([^)]*\)|[\w,\s]+)\s+in\b")
PUSH = re.compile(r"\.navigationDestination\s*\(|\bNavigationLink\b\s*(?=[({])")


def code(text):
    """The source with its comments and the words in its strings blanked, places kept."""
    out, at, size = [], 0, len(text)

    def blank(to):
        nonlocal at
        out.append(re.sub(r"[^\n]", " ", text[at:to]))
        at = to

    def comment():
        end, depth = at + 2, 1
        while end < size and depth:
            pair = text[end:end + 2]
            depth += (pair == "/*") - (pair == "*/")
            end += 2 if pair in ("/*", "*/") else 1
        return end

    def words(hashes, quote):
        """Past a string, whose `\\( … )` is code that may hold more strings."""
        shut = quote + hashes
        blank(at + len(hashes) + len(quote))
        while at < size and not text.startswith(shut, at):
            if text.startswith("\\" + hashes + "(", at):
                blank(at + len(hashes) + 2)
                depth = 1
                while at < size and depth:
                    if not step():
                        depth += (text[at] == "(") - (text[at] == ")")
                        blank(at + 1)
            elif len(quote) == 1 and text[at] == "\n":
                return
            else:
                blank(min(size, at + (2 if text[at] == "\\" and not hashes else 1)))
        blank(min(size, at + len(shut)))

    def step():
        """Whether a comment or a string starts here, and is now behind."""
        if text.startswith("//", at):
            end = text.find("\n", at)
            blank(size if end < 0 else end)
        elif text.startswith("/*", at):
            blank(comment())
        elif text[at] in '#"' and (m := STRING.match(text, at)):
            words(m.group(1), m.group(2))
        else:
            return False
        return True

    while m := MARK.search(text, at):
        out.append(text[at:m.start()])
        at = m.start()
        if not step():
            out.append(text[at])
            at += 1
    out.append(text[at:])
    return "".join(out)


def close(text, at):
    """The place just after the bracket that closes the one at `at`."""
    depth = 0
    for m in BRACKET.finditer(text, at):
        depth += 1 if m.group() in "([{" else -1
        if depth == 0:
            return m.end()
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


def parts(when, sign):
    """A condition split at each `sign` that is outside its brackets."""
    out, depth, start = [], 0, 0
    for i, c in enumerate(when):
        depth += (c == "(") - (c == ")")
        if depth == 0 and when.startswith(sign, i):
            out.append(when[start:i])
            start = i + len(sign)
    return out + [when[start:]]


def for_iphone(when):
    """What an `#if` condition is on an iPhone: true, false, or None when it turns on something else."""
    when = when.strip()
    for sign, wins in ("||", True), ("&&", False):
        each = parts(when, sign)
        if len(each) > 1:
            each = [for_iphone(part) for part in each]
            return wins if wins in each else None if None in each else not wins
    if when.startswith("!"):
        inside = for_iphone(when[1:])
        return None if inside is None else not inside
    if when.startswith("(") and close(when, 0) == len(when):
        return for_iphone(when[1:-1])
    if m := re.fullmatch(r"os\(\s*(\w+)\s*\)", when):
        return m.group(1) == "iOS"
    return {"canImport(UIKit)": True, "canImport(AppKit)": False, "canImport(Cocoa)": False}.get(when)


def on_iphone(text):
    """The source without its previews and what only another system builds, places kept."""
    out, off = [], []
    for row in text.split("\n"):
        if m := CONDITION.fullmatch(row):
            word, when = m.groups()
            if word == "if":
                # Whether this branch is left out, and whether an iPhone has already taken one.
                off.append((for_iphone(when) is False, for_iphone(when) is True))
            elif off and word == "endif":
                off.pop()
            elif off:
                taken = off[-1][1]
                here = True if word == "else" else for_iphone(when)
                off[-1] = (taken or here is False, taken or here is True)
        out.append(" " * len(row) if any(o[0] for o in off) else row)
    text = "\n".join(out)
    while m := PREVIEW.search(text):
        end = max(call(text, m.end())[2], m.end())
        text = text[:m.start()] + re.sub(r"[^\n]", " ", text[m.start():end]) + text[end:]
    return text


View = collections.namedtuple("View", "name where place private inside reads")
Maker = collections.namedtuple("Maker", "where type text")


def line(text, at):
    return text.count("\n", 0, at) + 1


class App:
    def __init__(self, root):
        self.files, self.types, self.views, self.makers = {}, {}, {}, {}
        for folder, folders, files in os.walk(root):
            folders[:] = sorted(f for f in folders if f not in SKIP)
            for name in sorted(files):
                where = os.path.relpath(os.path.join(folder, name), root)
                if name.endswith(".swift") and not re.search(r"Tests?/", where):
                    with open(os.path.join(folder, name), encoding="utf-8", errors="replace") as f:
                        self.files[where] = on_iphone(code(f.read()))
        for where, text in self.files.items():
            self.types[where] = [(m.start(), close(text, m.end() - 1), m.group(1)) for m in TYPE.finditer(text)]
            for m in VIEW.finditer(text):
                if not re.search(r"\bView\b", m.group(2)):
                    continue
                private = re.search(r"\b(?:file)?private\s*$", text[max(0, m.start() - 20):m.start()]) is not None
                found = READ.findall(own(text, m.end(), close(text, m.end() - 1) - 1))
                place = f"{where}:{line(text, m.start())}"
                self.views.setdefault(m.group(1), []).append(View(m.group(1), where, place, private, self.type(where, m.start()), found))
            for m in MAKER.finditer(text):
                at = m.end() - 1
                if m.group(1):
                    at = close(text, at)
                    result = RESULT.match(text, at)
                    if not result:
                        continue
                    at = result.end()
                made = Maker(where, self.type(where, m.start()), text[at + 1:close(text, at) - 1])
                self.makers.setdefault(m.group(1) or m.group(2), []).append(made)

    def type(self, where, at):
        """The type or extension that `at` is in."""
        inside = [span for span in self.types[where] if span[0] < at < span[1]]
        return max(inside)[2] if inside else None

    def view(self, where, inside, name, receiver):
        """The app's view of that name, as the type `inside` sees it, or after `receiver` and a dot."""
        seen = [v for v in self.views.get(name, []) if v.where == where or not v.private]
        for near in (lambda v: v.inside == (receiver or inside), lambda v: v.inside is None, lambda v: v.where == where):
            seen = [v for v in seen if near(v)] or seen
        return next((v for v in seen if not v.reads), seen[0]) if seen else None

    def made(self, where, inside, name, receiver):
        """The app's functions or properties that `name` can mean, written in the type `inside` or after `receiver` and a dot."""
        # `.settings` is a value, not a page of that name.
        if receiver in ("", "?", "return", "in", "else"):
            return []
        all_of = self.makers.get(name, [])
        if receiver is None:
            return ([m for m in all_of if m.type == inside] or [m for m in all_of if m.type is None and m.where == where]
                    or [m for m in all_of if m.type is None])
        named = [m for m in all_of if m.type == receiver]
        return named or (all_of if name != "body" and len({m.type for m in all_of}) == 1 else [])

    def pages(self, where, inside, text, seen):
        """The app's views that `text`, a builder in the type `inside`, makes itself."""
        found, i = [], 0
        name = re.compile(r"(?<![\w$#])(?:self\s*\.\s*)?(\w+)(?:\s*<[^>(){}\n]*>)?")
        while i < len(text):
            m = name.search(text, i)
            if not m:
                break
            word, i = m.group(1), m.end()
            before = re.compile(r"([\w)}\]?!]*)\s*\.\s*$").search(text[max(0, m.start() - 80):m.start()])
            receiver = before.group(1) if before else None
            after = space(text, i)
            called = after < len(text) and text[after] in "({"
            view = self.view(where, inside, word, receiver) if called or re.compile(r"\s*\.\s*init\b").match(text, i) else None
            if view and (receiver is None or receiver[:1].isupper()):
                found.append(view)
                i = self.past(text, call(text, i)[2])
                continue
            if receiver is None and word in ("let", "var"):
                # A name of its own, then what it is, which is read like the rest.
                own_name = name.search(text, i)
                i = own_name.end() if own_name else i
            elif receiver is None and word in ("if", "switch", "for", "while", "guard"):
                # Its condition makes no page.
                while i < len(text) and text[i] != "{":
                    i = close(text, i) if text[i] in "([" else i + 1
                i += 1
            elif receiver is None and word == "case":
                # What it matches makes no page.
                while i < len(text) and text[i] != ":":
                    i = close(text, i) if text[i] in "([{" else i + 1
            elif receiver is None and word in HOLDERS and called:
                arguments, closures, end = call(text, i)
                for held in ([arguments] if word == "AnyView" else []) + [HEADER.sub("", c[1]) for c in closures]:
                    found += self.pages(where, inside, held, seen)
                i = self.past(text, end)
            elif makers := self.made(where, inside, word, receiver):
                each = [self.pages(maker.where, maker.type, maker.text, seen | {maker}) for maker in makers if maker not in seen]
                if all(any(page.reads for page in pages) for pages in each):
                    found += sum(each, [])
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
                place = f"{where}:{line(text, m.start())}"
                inside = self.type(where, m.start())
                name_end = m.end() - 1 if m.group().startswith(".") else m.end()
                arguments, closures, _ = call(text, name_end)
                given = re.search(r"\bdestination\s*:\s*", arguments)
                labels = [c[0] for c in closures]
                if given:
                    rest = arguments[given.end():]
                    yield place, where, inside, HEADER.sub("", rest[1:close(rest, 0) - 1]) if rest.startswith("{") else re.sub(r",\s*\w+\s*:.*", "", rest, flags=re.S)
                elif "destination" in labels:
                    yield place, where, inside, HEADER.sub("", closures[labels.index("destination")][1])
                elif closures and not re.search(r"\bvalue\s*:", arguments):
                    yield place, where, inside, HEADER.sub("", closures[0][1])

    def faults(self):
        """Each push of a page that reads the environment itself, with those pages."""
        for place, where, inside, builder in self.pushes():
            views = [v for v in self.pages(where, inside, builder, frozenset()) if v.reads]
            if views:
                yield place, list({v.place: v for v in views}.values())


def report(root):
    app = App(root)
    faults = list(app.faults())
    for place, pages in faults:
        file, at = place.rsplit(":", 1)
        named = "; ".join(f"{page.name} ({page.place}) reads {', '.join(page.reads)}" for page in pages)
        print(f"::error file={file},line={at},title=A page pushed here can freeze as it opens::Make it in OuroPushedPage {{ … }}, or before the app has "
              "it, in a small view that holds only a closure, because a pushed page that reads the environment itself can be rebuilt "
              f"without end. {named}.")
    print(f"{len(list(app.pushes()))} pushes read, {len(faults)} that can freeze as they open.")
    return faults


def selftest():
    page = "struct Page: View {\n  @Environment(\\.dismiss) private var dismiss\n  var body: some View { Text(\"\") }\n}\n"
    calm = ("struct Calm: View {\n  @State private var app = 1\n  // @Environment(\\.dismiss) var dismiss\n"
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
            return [(place, page.name, list(page.reads)) for place, pages in app.faults() for page in pages]

    def home(push, more=""):
        return f"struct Home: View {{\n  var body: some View {{\n    NavigationStack {{ Root()\n{push}\n    }}\n  }}\n{more}\n}}\n"
    hit = [("App/A0.swift:4", "Page", ["\\.dismiss"])]
    for push in (".navigationDestination(isPresented: $on) { Page() }",
                 ".navigationDestination(for: Mac.ID.self) { id in Page(id) }",
                 ".navigationDestination(item: $item) { [app] (id: Int) in if let mac = app.mac(id) { Page(mac).navigationTitle(mac.name) } else { Text(\"\") } }",
                 ".navigationDestination(for: Int.self, destination: { id in Page() })",
                 ".navigationDestination(for: Int.self) { id in VStack(spacing: 0) { Page(); Calm() }.padding() }",
                 "NavigationLink { Page() } label: { Text(\"Go\") }", "NavigationLink(\"Go\") { Page() }",
                 "NavigationLink(destination: Page(a, b: 1)) { Text(\"Go\") }", "NavigationLink(\"Go\", destination: Page())",
                 ".navigationDestination(for: Int.self, destination: Page.init)", ".navigationDestination(for: Int.self) { _ in Kitchen.Page() }",
                 ".navigationDestination(for: Int.self) { r in VStack { Text(\"\\(r.u ?? \"https://x.y\")\") }; Page() }",
                 ".navigationDestination(for: Int.self) { _ in\n#if os(iOS)\nPage()\n#else\nPage()\n#endif\n}"):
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
    routes = ("enum Route {\n  @ViewBuilder var view: some View { switch self { case .a: Page() } }\n"
              "  static func any(_ r: Route) -> AnyView { AnyView(Page()) }\n}\nextension Home { func far() -> some View { Page() } }\n")
    for push in ("$0.view", "route in route.view", "_ in Route.any(.a)", "_ in far()"):
        assert told(home(f".navigationDestination(for: Route.self) {{ {push} }}"), page, routes) == hit, push
    other = "struct Other: View {\n  var body: some View { content }\n  var content: some View { Page() }\n}\n"
    assert told(home(".navigationDestination(isPresented: $on) { content }", "  var content: some View { Calm() }") + other, page, calm) == []
    mine, theirs = "private struct Page: View { var body: some View { Text(\"\") } }\n", "private " + page
    assert told(home(".navigationDestination(isPresented: $on) { Page() }") + mine, theirs) == [], "another file's private page"
    assert told("/* /* */ " + home(".navigationDestination(isPresented: $on) { Page() }").replace("\n", " ") + "*/", page) == []
    assert told(home(".navigationDestination(for: Route.self) { _ in loop() }", "  func loop() -> some View { loop() }"), page) == []
    assert told(home(".navigationDestination(isPresented: $on) { Page() }"), page, name="AppUITests/A.swift") == []
    # A name that could be the page, and isn't.
    settings = ("  private var settings: some View { Page() }\n  func page(_ n: Int) -> some View { Calm() }\n"
                "  func page(for r: Route) -> some View { Page() }")
    for push in ("r in switch r { case .settings: OuroPushedPage { settings } }", "r in switch r { case .a, .settings: Calm() }",
                 "r in switch r { case .settings(let id): Calm(id) }", "r in switch r { case let .settings(id): Calm(id) }", "_ in page(1)",
                 "_ in List { ForEach(rows) { Page($0) } }", "r in switch r { case Route.settings: Calm() }",
                 "r in switch r { case Route.a(id: let id), Route.settings: Calm(id) }", "r in Calm(r); r.a ? .settings : .home",
                 "_ in GeometryReader { settings in Calm(settings) }"):
        assert told(home(f".navigationDestination(for: Route.self) {{ {push} }}", settings), page, calm) == [], push
    named = home(".navigationDestination(for: Route.self, destination: { settings in Calm(settings) })", settings)
    assert told(named, page, calm) == [], "a closure's own name"
    assert told(home("NavigationLink { settings } label: { Text(\"\") }", settings), page, calm) == hit
    mac = "#if os(macOS)\n" + page + "#else\nstruct Page: View { var body: some View { Text(\"\") } }\n#endif\n"
    push = home(".navigationDestination(isPresented: $on) { Page() }")
    assert told(push, mac) == [], "a page for the Mac"
    assert told(push, mac.replace("macOS", "iOS")) == hit, "a page for the iPhone"
    for read, said in (("@OuroKeptState private var on = false", "OuroKeptState"), ("@ScaledMetric(relativeTo: .body) var size = 10.0", "ScaledMetric"),
                       ("@SwiftUI.ScaledMetric var size = 10.0", "ScaledMetric"), ("@Environment(AppModel.self) private var app", "AppModel.self"),
                       ("@SwiftUI.Environment(\\.dismiss) var dismiss", "\\.dismiss"), ("@Environment (\\.dismiss) var dismiss", "\\.dismiss"), ("@State private var on = false", None),
                       ("@AppStorage(\"on\") private var on = false", None)):
        assert told(push, page.replace("@Environment(\\.dismiss) private var dismiss", read)) == ([("App/A0.swift:4", "Page", [said])] if said else []), read
    for when in ("xs.contains(where: { $0.a }), case .a = r", "xs.contains(where: { $0.a }), r.b"):
        assert len(told(".navigationDestination(for: Int.self) { r in if " + when + " { Page() } }", page)) == 1, when
    empty = "struct Page: View { var body: some View { Text(\"\") } }\n"
    for when, found in (("os(macOS) || os(tvOS)", 0), ("canImport(AppKit)", 0), ("os(visionOS)", 0), ("!(os(iOS) || os(visionOS))", 0),
                        ("os(iOS) && !DEBUG", 1), ("os(macOS) || DEBUG", 1), ("DEBUG", 1), ("os(iOS) || os(visionOS)", 1)):
        assert len(told(push, f"#if {when}\n{page}#endif\n")) == found, when
    assert told(push, f"#if os(iOS) || os(visionOS)\n{empty}#else\n{page}#endif\n") == [], "the other systems' page"
    assert told(push, f"#if os(macOS)\n#elseif os(iOS)\n{empty}#else\n{page}#endif\n") == [], "after the iPhone's branch"
    assert told("struct Home_Previews: PreviewProvider {\n" + push + "}\n", page) == [], "an older preview"
    assert told("#Preview(\"One\") {\n" + push + "}\n", page) == [], "a preview"
    assert told(push, page, "struct Page: View { var body: some View { Text(\"\") } }\n") == [], "two pages of one name"
    kitchen = "enum Kitchen { " + page + "}\nenum Garden { struct Page: View { var body: some View { Text(\"\") } } }\n"
    for name, found in ("Kitchen", 1), ("Garden", 0):
        assert len(told(home(f".navigationDestination(isPresented: $on) {{ {name}.Page() }}"), kitchen)) == found, name
    print("pushed-pages selftest: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        sys.exit(bool(report(sys.argv[1])))
    else:
        sys.exit(__doc__)
