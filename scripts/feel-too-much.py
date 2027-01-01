#!/usr/bin/env python3
"""Is the app getting to be too much for somebody new? A report for whoever is building it. It blocks nothing.

    python3 -I scripts/feel-too-much.py now/ [before/] [--read] [--source <the app's folder>] [--grew <file>]
        [--small <folder> [--small-before <folder>]...] > report.md
    python3 -I scripts/feel-too-much.py --selftest

`now/` and `before/` are what `xcrun xcresulttool export attachments --path <run>.xcresult --output-path <folder>` saved
from a test that ran `feel.savePages()`, on this build and on the last release. The counts need no model. `--read` also
asks fresh models, who see only the pictures, what gets in their way, and which pages of the main job (saved as "Main job
1: …" before any tap, then one after each) people would only tap through; it needs the `claude` command, signed in. `--source`
lists the pages in the app's code that no saved page shows, by their titles. `--grew` writes only what asks more of people
than `before/` did, and an empty file when nothing does. `--small` is the same pages from a shut iPhone Duo, where the main
screen has to fit without scrolling (#736).

A number says what changed since the last release, never that a screen is too much: in the trial (docs/ouro-feel/
taste-rubric.md, "Before the build goes out") calm screens had as many choices as busy ones.
"""
import importlib.util, json, os, pathlib, re, shutil, statistics, sys, tempfile
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor

READS = 3
ROW = re.compile(r"^( *)(?:→)?(\w[\w ()]*?), 0x[0-9a-f]+(?:, pid: \d+)?(.*)$")
FRAME = re.compile(r"\{\{(-?[\d.]+), (-?[\d.]+)\}, \{([\d.]+), ([\d.]+)\}\}")
LABEL = re.compile(r"label: '(.*?)'(?=, (?:identifier|value|placeholderValue|title|Selected|Disabled|Keyboard|Focused)|$)")
IDENTIFIER = re.compile(r"identifier: '(.*?)'(?:, |$)")
TYPED = re.compile(r"\b(?:value|placeholderValue): (?:'(.*?)'|(.*?))(?=, (?:identifier|label|value|placeholderValue|title|Selected|Disabled|Keyboard|Focused)|$)")
PRESS = {"Button", "Link", "Switch", "Toggle", "Slider", "TextField", "SecureTextField", "SearchField", "TextView", "Stepper",
         "MenuButton", "PopUpButton", "Segmented Control", "DatePicker", "PickerWheel"}
SCROLL = {"ScrollView", "Table", "CollectionView", "WebView"}
CHROME = {"TabBar", "Keyboard"}
EMOJI = re.compile("[\U0001F000-\U0001FAFF\u2600-\u27BF\u2B00-\u2BFF]")
TITLE = re.compile(r"\bnavigationTitle\(|\bouroSheet\((?=[^{]*?\btitle:)")
WRAPS = re.compile(r"\bfunc (\w+)\(_ (\w+): String\b")
NOT_YET = re.compile(r"\bnot yet\b|\blocked\b|\bcoming soon\b", re.I)
WALK = """These are %d screenshots of one app you have never seen: each of its main screens, from its top to its end. You are the person holding the phone. Nobody has told you anything about it.
- app: what do you think this app is for, in one sentence?
- next: after the last screen, what would you do?
- in_the_way: what, if anything, across these screens makes the app slower or harder to understand and use? Give one entry for each separate thing, and the numbers of the screens it is on. Leave it empty if nothing does.
Answer with JSON only: {"app": "...", "next": "...", "in_the_way": [{"what": "...", "why": "...", "screens": [1]}]}"""
JOB = """These are %d screenshots of one person using an app, in order: from opening it to finishing the thing most people open it for. They show %s. A step with more than one screenshot is one screen, scrolled from its top to its end. The person did it the way most people do.
- job: what did they get done, in one sentence?
- tapped_through: which steps, if any, could most people pass with nothing changed on them, because the choices were already made or the words already written, and all that was left was to press on? Look at what is set when the screen opens and whether anything on it is different when it is left. For each, say what the person would lose if its button were on the screen before, and where what it shows could go instead.
Leave out the first step and the last. Leave out a screen that needs a choice the app can't make for somebody, one that shows a cost before it is paid or a loss before it is final, and one people came to read. Leave the list empty if there is none.
Answer with JSON only: {"job": "...", "tapped_through": [{"step": 2, "what": "...", "why": "...", "instead": "..."}]}"""
SAME = """Several people who had never seen an app each listed what got in their way. Group the entries that are about the same thing on the same screen. Put every entry in exactly one group, and give each group one plain sentence that says no more than its entries do.
Answer with JSON only: {"groups": [{"thing": "...", "entries": ["1.1", "2.3"]}]}

%s"""


def parse(tree):
    """The elements of the front layer: with a sheet open, the page behind it is still in the tree but not in the way."""
    nodes, up, layers, window = [], [], 0, None
    for line in tree.splitlines():
        if line.startswith("Path to element"):
            break
        m = ROW.match(line)
        if not m:
            continue
        depth, kind, rest = len(m[1]), m[2].strip(), m[3]
        while up and up[-1]["depth"] >= depth:
            up.pop()
        frame, label = FRAME.search(rest), LABEL.search(rest)
        id = IDENTIFIER.search(rest)
        node = {"depth": depth, "kind": kind, "id": id[1] if id else "", "over": tuple(up), "frame": tuple(map(float, frame.groups())) if frame else None,
                "name": label[1].replace("\ufe0f", "").strip() if label else "", "typed": [a or b for a, b in TYPED.findall(LABEL.sub("", rest))], "off": bool(re.search(r"(?:^|, )Disabled\b", LABEL.sub("", rest))),
                "up": {a["kind"] for a in up}, "in": [(a["name"], a["frame"]) for a in reversed(up) if a["frame"]]}
        if window is None and kind.startswith("Window") and node["frame"] and node["frame"][2] > 0:
            window = node
        elif window and depth > window["depth"]:
            layers += up[-1] is window
            node["layer"] = layers
            nodes.append(node)
        elif window:
            break
        up.append(node)
    front = max((n["layer"] for n in nodes if n["name"]), default=0)
    return [n for n in nodes if n["layer"] == front and n["frame"]], window["frame"] if window else (0, 0, 1, 1)


def titles(tree):
    """What a look shows as a title or as words on the page. The name of a button that leads to a page is not that page."""
    nodes, _ = parse(tree)
    named = set(re.findall(r"^ *NavigationBar, .*?identifier: '(.*?)'(?:, |$)", tree, re.M))
    return named | {n["name"] for n in nodes if n["kind"] == "StaticText" and not PRESS & n["up"]}


def declared(root):
    """[(titles, place)]: every title the app's code gives a page or a sheet. A title with a value in it is known by the words
    before the value, and one that is all value not at all."""
    shapes, found = sibling("feel-shapes"), []
    texts = {}
    for folder, folders, files in os.walk(root):
        folders[:] = sorted(f for f in folders if f not in shapes.SKIP and not re.search(r"Tests?$", f))
        for name in sorted(files):
            if name.endswith(".swift"):
                path = pathlib.Path(folder, name)
                texts[os.path.relpath(path, root)] = shapes.code(path.read_text(errors="replace"))
    # An app's own modifier that hands its first words on to navigationTitle.
    own = {m[1] for text in texts.values() for m in WRAPS.finditer(text) if f"navigationTitle({m[2]})" in text[m.end():m.end() + 2000]}
    call = re.compile(TITLE.pattern + "".join(rf"|(?<!func )\b{name}\(" for name in sorted(own)))
    for where, text in texts.items():
        for m in call.finditer(text):
            rest = text[m.end():m.end() + 400]
            if m[0].startswith("ouroSheet"):
                rest = rest[rest.index("title:"):] if "title:" in rest else ""
            said, depth, i = [], 0, 0
            while i < len(rest) and depth >= 0 and not (depth == 0 and rest[i] == ","):
                if rest[i] == '"':
                    words = re.match(r'"((?:[^"\\\n]|\\[^(])*)("|\\\()', rest[i:])
                    if not words:
                        break
                    said.append((words[1].replace('\\"', '"'), words[2] == '"'))
                    if words[2] != '"':
                        break  # the value may hold words of its own
                    i += words.end()
                    continue
                depth += {"(": 1, ")": -1}.get(rest[i], 0)
                i += 1
            said = [(t, whole) for t, whole in said if len(t.strip()) > 1]
            if said:
                found.append((said, f"{where}:{text.count(chr(10), 0, m.start()) + 1}"))
    return found


def unsaved(root, trees):
    seen = set().union(*map(titles, trees))
    return [(" or ".join(f"“{t}{'' if whole else '…'}”" for t, whole in said), where) for said, where in declared(root)
            if not any(t in seen if whole else any(s.startswith(t) for s in seen) for t, whole in said)]


def count(trees):
    """One page, from its looks: the first at its top, the last at its end."""
    choices, not_yet, words, emoji, tall, down, was = set(), set(), {}, defaultdict(set), 1.0, 0.0, {}
    for tree in trees:
        nodes, window = parse(tree)
        page = [n for n in nodes if not CHROME & (n["up"] | {n["kind"]})]
        inner = [n for n in page if SCROLL & n["up"] and n["kind"] not in SCROLL and n["frame"][3] > 0]
        # How far it scrolled since the last look: what most of what is in both looks moved by. A web view is told apart from
        # the app's own, and the one that scrolled is the page: a chapter behind a card stays put while the card scrolls.
        at = {(n["kind"], n["name"], "WebView" in n["up"]): n["frame"][1] for n in inner if n["name"]}
        moved = {web: [was[k] - y for k, y in at.items() if k in was and k[2] == web] for web in (False, True)}
        shift = {web: max(0, statistics.median(by)) for web, by in moved.items() if by}
        down, was = down + (max(shift.values()) if shift else window[3] if was else 0), at
        still = {web for web, by in shift.items() if by < 1 <= max(shift.values())}
        # Nor is a web view more page before it scrolls: behind a card, a book can give its place as lower than it is. And a box
        # with no name, taller than the screen, can be a list's own, as tall as the list guessed before it had its rows.
        if tree is trees[0] or shift and max(shift.values()) < 1:
            still.add(True)
        tall = max([tall] + [(down + n["frame"][1] + n["frame"][3]) / window[3] for n in inner if (n["name"] or n["kind"] != "Other" or n["frame"][3] <= window[3]) and n["frame"][2] <= window[2] and ("WebView" in n["up"]) not in still])
        for n in page:
            if not n["name"] or n["frame"][3] < 4:
                continue  # nobody can see it: what an app writes down for its own tests is a point tall
            if n["kind"] in PRESS:
                (not_yet if n["off"] or NOT_YET.search(n["name"]) else choices).add(plain(n["name"]))
            # What's in a web view is a book's words or a site's, not the app's, and a reader has a whole chapter in it.
            if n["kind"] == "StaticText" and "WebView" not in n["up"]:
                said = plain(WHEN.sub(" ", n["name"]))
                words[said] = len(said.split())
            for e in EMOJI.findall(n["name"]):
                text = re.sub(r"^(\W+) #$", r"\1", plain(n["name"]))  # a tally beside it is the same use of it
                # By itself it says nothing, so quote what it sits in: a tile or a badge, never the whole page.
                holder = next((plain(name) for name, f in n["in"] if re.search(r"[^\W\d_]", name) and f[3] < window[3] / 2), "")
                if e in holder:
                    continue  # the holder's own name already quotes it
                emoji[e].add((text, "" if re.search(r"[^\W\d_]", text) else holder))
    return {"tall": round(tall, 1), "down": down, "choices": choices, "not_yet": not_yet, "words": sum(words.values()), "emoji": emoji}


def covered(trees):
    """What can be pressed but sits behind the tab bar at the page's end, where no more scrolling brings it out (#631)."""
    nodes, window = parse(trees[-1])
    bar = next((i for i, n in enumerate(nodes) if n["kind"] == "TabBar" and 0 < n["frame"][3] < window[3] * 0.3 and n["frame"][1] > window[3] / 2), None)
    # With more of the page still below the screen, the saving stopped before its end. A keyboard hides the bar and puts itself away.
    if bar is None or any(n["kind"] == "Keyboard" for n in nodes) or any(
            n["name"] and SCROLL & n["up"] and "WebView" not in n["up"] and n["frame"][1] >= window[3] for n in nodes[:bar]):
        return []
    x, y, w, h = nodes[bar]["frame"]
    def behind(n):
        left, top, wide, high = n["frame"]
        # Its middle is where a tap on it goes. A thing as tall as a quarter of the screen is an area to press, and what shows is enough.
        return 4 <= high <= window[3] / 4 and x < left + wide / 2 < x + w and y < top + high / 2 < y + h
    # Drawn before the bar, so under it; what comes after it in the tree is over it.
    return sorted({plain(n["name"]) for n in nodes[:bar] if n["kind"] in PRESS and n["name"] and not PRESS & n["up"] and behind(n)})


AFTER = "After the main job"


def even(tops):
    """Whether four lines of text come one after another with the same space between them, as a list's do."""
    gaps = [b - a for a, b in zip(sorted(tops), sorted(tops)[1:])]
    return any(max(some) - min(some) <= 1 for some in zip(gaps, gaps[1:], gaps[2:]))


def alike(looks):
    """How many rows a list has, from the (name, height) pairs of each look at it: a name counts as often as one look shows
    it, and one thing over twice as tall as the rest, with nothing else about its height, is a card beside the list."""
    most = Counter()
    for look in looks:
        most |= Counter(look)
    heights = [h for _, h in most.elements()]
    usual = statistics.median(heights)
    return sum(h <= usual * 2 or sum(h * 0.8 <= other <= h * 1.25 for other in heights) > 1 for h in heights)


def fit(trees):
    """Whether a page fits its screen: how much of it is past the end, whether it is a list or how many rows it has like one, and
    what is on it."""
    kept, read, listed, rowed, edges, whole = {}, {}, False, set(), [], (0, 0, 1, 1)
    likes, looks = defaultdict(list), []
    for tree in trees:
        nodes, whole = parse(tree)
        looks.append(nodes)  # kept, so that id() below names one box only
        wide, high = whole[2:]
        rows, lines, here, alikes = defaultdict(dict), defaultdict(set), {}, defaultdict(list)
        for n in nodes:
            (x, y, w, h), over = n["frame"], n["over"]
            if n["kind"] in SCROLL - {"ScrollView"} and w * 2 > wide and h * 2 > high:
                listed = True
            inside = next((i for i, o in enumerate(over) if o["kind"] in SCROLL), None)
            # A shelf that scrolls sideways is one thing on the page, and what's on it isn't the page's.
            if inside is None or not n["name"] or h < 4 or CHROME & (n["up"] | {n["kind"]}) or "scroll bar" in n["name"]:
                continue
            within = over[inside + 1:]
            if n["kind"] == "StaticText" and not PRESS & n["up"]:
                read[plain(n["name"])] = len(n["name"].split())
                lines[round(x), round(h)].add(y)
                alikes[round(x), round(h)].append((n["name"], round(h)))
            if n["kind"] in PRESS | {"Cell", "Other"} and w * 4 >= wide and h >= 30:
                rows[n["kind"], round(x), round(w)][round(y)] = n["name"]
                alikes[n["kind"], round(x), round(w)].append((n["name"], round(h)))
            if any(o["name"] or o["kind"] in PRESS for o in within) or n["kind"] == "Image":
                continue
            if 0 <= x and x + w <= wide and w < wide:
                edges += [x, x + w]
            # The smallest box it shares with others is how the page groups it.
            groups = {id(o) for o in within if o["frame"] and o["frame"][3] * 2 < high}
            key = n["kind"], n["id"], plain(n["name"])
            if here.setdefault(key, n["name"]) != n["name"]:
                key += (n["name"],)  # "Room 1" and "Room 2" are two things
            kept.setdefault(key, {"name": n["name"], "kind": n["kind"], "id": n["id"], "frame": n["frame"], "groups": groups})
        for k, some in alikes.items():
            likes[k].append(some)
        rowed |= {k for k, names in rows.items() if len(set(names.values())) > 3} | {k for k, tops in lines.items() if even(tops)}
    # iOS keeps a strip of a shut Duo's screen for the clock and the tabs, so how wide the page is shows in where its things end.
    page = min(edges) + max(edges) if edges else whole[2]
    for t in kept.values():
        t["share"] = t["frame"][2] / page
    return {"past": count(trees)["down"], "high": whole[3], "things": kept, "listed": listed, "rows": max([alike(likes[k]) for k in rowed] + [sum(read.values()) if sum(read.values()) > 150 else 0])}


JUST_NOW = re.compile(r"\b(?:just now|(?:[1-5]|a|one) min(?:ute)?s? ago)\b", re.I)
# With a dot it could be a price, unless it says am or pm.
SAID_TIME = re.compile(r"\b(\d{1,2})(?::(\d\d)(?:\s?([AP])\.?M\b)?|\.(\d\d)\s?([AP])\.?M\b)", re.I)
COMMON = set("about after been before from have into just more some than that then there they this what when will with your".split())


def same_thing(things, before=None):
    """[(what it is about, one, another)] for two things on one page about the same thing: they give the same time and share
    a word, or say the same four words in a row. Of what wasn't there `before` the main job, a time and a "just now" are
    both about what was just done."""
    all_of = list(things.values())
    said_before = {t["name"] for t in (before or {}).values()}
    fresh = [before is not None and t["name"] not in said_before for t in all_of]
    # "3 minutes ago" that now says 4 was there before.
    came = [before is not None and key not in before for key in things]
    def clock(name):
        return {"".join(filter(None, m.groups())).lower(): m[0] for m in SAID_TIME.finditer(name)}
    def words(name):
        return {w for w in re.findall(r"[^\W\d_]+", name.lower()) if len(w) > 3} - COMMON
    def runs(name):
        parts = [re.findall(r"[^\W_]+(?:['’][^\W_]+)*", part) for part in re.split(r"[,;:.!?·•—\n]+", name.lower())]
        return {tuple(part[i:i + 4]) for part in parts for i in range(len(part) - 3)}
    out = []
    for i, a in enumerate(all_of):
        for j, b in enumerate(all_of[i + 1:], i + 1):
            alike = a["kind"] == b["kind"] and all(abs(p - q) < 1 for p, q in zip(a["frame"][2:], b["frame"][2:]))
            if alike or a["groups"] & b["groups"] or a["name"] == b["name"]:
                continue
            at, too = clock(a["name"]), clock(b["name"])
            both = [said for time, said in at.items() if time in too]
            if both and (words(a["name"]) & words(b["name"]) or fresh[i] and fresh[j]):
                out.append((both[0], a["name"], b["name"]))
            elif fresh[i] and fresh[j] and (at and came[j] and JUST_NOW.search(b["name"]) or too and came[i] and JUST_NOW.search(a["name"])):
                out.append(("what was just done", a["name"], b["name"]))
            elif runs(a["name"]) & runs(b["name"]):
                out.append(("the same thing", a["name"], b["name"]))
    return out


def shrunk(things, *others):
    """[(than what, [names])] for each big thing that is smaller here than somewhere else. `others` is [(words, things, whether
    it's the same phone)]; on another phone, a thing is as big as its share of the page's width."""
    out, frames = defaultdict(list), []
    # The widest first: what is drawn inside one that got smaller says nothing more.
    for key, t in sorted(things.items(), key=lambda kt: -kt[1]["frame"][2]):
        x, y, w, h = t["frame"]
        if t["kind"] not in PRESS | {"Other"} or t["share"] < 0.25 or any(a <= x + w / 2 <= a + c and b <= y + h / 2 <= b + d for a, b, c, d in frames):
            continue
        for words, them, same in others:
            was = them.get(key)
            if was and (was["frame"][2] - w >= 8 and was["frame"][3] >= h if same else was["share"] - t["share"] >= 0.1):
                out[words].append(t["name"])
                frames.append(t["frame"])
                break
    return list(out.items())


def cut_off(past, high):
    """How much of a page is past the end of the screen, for somebody who doesn't count in points."""
    if past > high:
        return "More than a screen of it is"
    if past * 100 < high * 8:
        return "A little of it is"
    sizes = ((0.1, "A tenth"), (0.2, "A fifth"), (0.25, "A quarter"), (0.33, "A third"), (0.5, "Half"), (0.67, "Two thirds"), (0.8, "Four fifths"), (1, "All"))
    said = min(sizes, key=lambda size: abs(size[0] - past / high))[1]
    return "About a screen is" if said == "All" else f"About {said[0].lower()}{said[1:]} of a screen is"


def main_screen(small, before, big=None):
    """(what to say of the screen the app opens on, which of it is new). `small` and `before` are {page: fit()} from the
    smallest phone, on this build and the last; `big` is this build's from a bigger one."""
    def first(pages):
        return next(iter(main_job(pages) or [page for page in pages if page != AFTER and not page.lower().startswith("first run")]), None)
    # The bigger phone's pages say which screen it is: when the smallest one lost it, the next it saved is another screen.
    opening = first(big) if big and main_job(big) else first(small)
    if not opening:
        return [], []
    name, phone = quote(re.sub(r"(?i)^main job \d+\W*", "", opening) or opening), "a shut iPhone Duo" if big is not None else "this phone"
    if opening not in small:
        return [f"- {name} wasn't saved on {phone}, so nothing here says whether it fits."], []
    def when(page):
        return "when the app opens" if page == opening else "after its main job"
    said, new, fits = [], [], []
    for page in (opening, AFTER):
        if page not in small:
            if max(len(main_job(small)), len(main_job(big or {}))) > 1:
                said.append(f"- **{name} wasn't checked after its main job.** Save the main job last in its test, since that is where the test has to end. If it is last, look for a failed test, or update Ouro UI.")
            continue
        now, was = small[page], before.get(page) or (before.get(first(before)) if page == opening else None)
        if now["past"] < 8:
            fits.append(page)
            continue
        names = [quote(t["name"]) for t in now["things"].values()]
        holds = f"  - On it: {', '.join(names[:12])}{f' and {len(names) - 12} more' if len(names) > 12 else ''}."
        other = big and (big.get(page) or big.get(opening))
        # More than half a screen too long may be how it was built, as Spoonjoy's Kitchen is, unless something shows it was
        # meant to fit: it does on a bigger phone, it did when the app opened, or it nearly did in the last build.
        meant = other and other["past"] < 8 or page == AFTER and small[opening]["past"] < 8 or was and was["past"] * 2 <= was["high"]
        # Rows could be a list or a menu, and nothing on the page says which. A page that fitted without them, or with as
        # many, grew some other way than a list does.
        fitted = any(one and one["past"] < 8 and (not one["rows"] or one["rows"] >= now["rows"]) for one in (was, page == AFTER and small[opening]))
        if now["listed"] or now["rows"] and not fitted:
            if now["listed"]:
                said.append(f"- {name} is a list{'' if page == opening else ' after its main job'}, so it wasn't judged.")
            else:
                said += [f"- {name} doesn't fit {phone} {when(page)}: {cut_off(now['past'], now['high'])[0].lower()}{cut_off(now['past'], now['high'])[1:]} cut off. It looks like a list, which is meant to scroll, so this isn't counted as news.", holds]
            if page == opening and (now["listed"] or small.get(AFTER, now)["rows"]):
                return said, []
            continue
        if now["past"] * 2 > now["high"] and not meant:
            said += [f"- {name} runs more than half a screen past the end {when(page)}. That may be how it was built, so it wasn't judged.", holds]
            continue
        last = ("" if was is None else " It fitted in the last build." if was["past"] < 8
                else " It was like this in the last build too." if now["past"] < was["past"] + 8 else " It's worse than in the last build.")
        lines = [f"- **{name} doesn't fit {phone} {when(page)}.** {cut_off(now['past'], now['high'])} cut off.{last}", holds]
        lines += [f"  - Smaller than {words}: {', '.join(map(quote, smaller))}." for words, smaller in shrunk(
            now["things"], *([("when the app opens", small[opening]["things"], True)] if page == AFTER else []),
            *([("in the last build", was["things"], True)] if was else []), *([("on a bigger phone", other["things"], False)] if other else []))]
        lines += [f"  - Both about {quote(about) if SAID_TIME.fullmatch(about) else about}: {quote(a)} and {quote(b)}."
                  for about, a, b in same_thing(now["things"], small[opening]["things"] if page == AFTER else None)[:3]]
        said += lines
        if was is None or now["past"] >= was["past"] + 8:
            new += lines
    if fits:
        said.insert(0, f"- {name} fits {phone}{', before and after its main job' if len(fits) > 1 else ' ' + when(fits[0])}.")
    return said, new


def shifted(before, after):
    """What moved up or down on a page that stayed open through a tap, with nothing on it to say why (#631): [(name, points
    down)]. A scroll, a new page, and a thing put in, taken out or grown to another size all say why."""
    def look(tree):
        nodes, _ = parse(tree)
        leaves = [n for n, then in zip(nodes, nodes[1:] + [{"depth": 0}]) if then["depth"] <= n["depth"] and n["frame"][3] >= 1
                  and (n["kind"] != "Other" or n["name"]) and "scroll bar" not in n["name"]]
        return [[n for n in some if not (CHROME | {"NavigationBar", "Toolbar", "WebView"}) & (n["up"] | {n["kind"]})] for some in (nodes, leaves)]
    (was, parts), (now, parts_now) = look(before[0]), look(after[0])
    raw = {n["name"] for n in was} & {n["name"] for n in now}
    def things(nodes):
        found = defaultdict(list)
        for n in nodes:
            if n["name"] and n["frame"][3] >= 4 and n["kind"] in PRESS | {"StaticText", "Image"} and not PRESS & n["up"]:
                # "3 left" that became "2 left" is the same thing.
                found[bool(SCROLL & n["up"]), n["kind"], n["name"] if n["name"] in raw else plain(n["name"])].append(n["frame"])
        return {k: f[0] for k, f in found.items() if len(f) == 1}
    was, now = things(was), things(now)
    both = [k for k in was if k in now]
    if len(both) < 3 or len(both) * 3 < len(was) * 2:
        return []  # another page
    still = {k for k in both if all(abs(a - b) < 2 for a, b in zip(was[k], now[k]))}
    # The same size, straight up or down: a wheel that turned, a row that was swiped or a picture that grew was meant to move.
    moved = {k: now[k][1] - was[k][1] for k in both if abs(now[k][1] - was[k][1]) >= 8 and all(abs(was[k][i] - now[k][i]) < 2 for i in (0, 2, 3))}
    out = []
    for area, by in sorted({(k[0], round(d)) for k, d in moved.items()}):
        group = [k for k, d in moved.items() if (k[0], round(d)) == (area, by)]
        tops = [min(at[k][1] for k in group) for at in (was, now)]
        # Without a thing above it that stayed, the page scrolled. With one it moved past, the page was put in another order.
        if not any(k[0] == area and was[k][1] < tops[0] and now[k][1] < tops[1] for k in still) or any(
                (was[k][1] < was[g][1]) != (now[k][1] < now[g][1]) for k in both for g in group if k[0] == area and abs(was[k][1] - was[g][1]) >= 8):
            continue
        sizes = [[(n["kind"], round(n["frame"][3]), n["frame"][1] < top) for n in some if bool(SCROLL & n["up"]) == area] for some, top in ((parts, tops[0]), (parts_now, tops[1]))]
        above = [sorted((kind, high) for kind, high, over in some if over) for some in sizes]
        below = [sum(high for _, high, over in some if not over) for some in sizes]
        # What is kept in the middle or at the bottom moves up for more below it, and down for less.
        if above[0] == above[1] and (below[1] - below[0]) * by >= 0:
            out += [(name, by) for name in dict.fromkeys(plain(k[2]) for k in group)]
    return out


def after_a_tap(pages):
    """{page: [what is wrong there]}, from the saved looks: what no picture of one page by itself gives away (#631)."""
    wrong = defaultdict(list)
    for page, (trees, _) in pages.items():
        looks = [t.read_text(errors="replace") for t in trees]
        if looks and len(looks) < 40:  # after 40 looks its end was never reached
            wrong[page] += [("Behind the tab bar, where nobody can press it", name) for name in covered(looks)]
    for steps in ("main job", "first run"):
        walk = numbered(pages, steps)
        for a, b in zip(walk, walk[1:]):
            if pages[a][0] and pages[b][0]:
                moves = shifted(*([t.read_text(errors="replace") for t in pages[p][0][:1]] for p in (a, b)))
                wrong[b] += [(f"Moved {abs(by)} points {'down' if by > 0 else 'up'} from one step to the next, with nothing put in or taken out to move it", name) for name, by in moves]
    return {page: found for page, found in wrong.items() if found}


# What the time of day, the week or the year puts on a page. It isn't counted as words, or the same page would grow by itself.
CLOCK = r"\d{1,2}(?::\d\d){1,2}(?:\s?(?:[AP]M|[AP]\.M\.?))?|\d{1,2}\s?(?:[AP]M|[AP]\.M\.?)"
MONTH = r"(?:Jan(?:uary)?|Feb(?:ruary)?|Apr(?:il)?|June?|July?|Aug(?:ust)?|Sept?(?:ember)?|Oct(?:ober)?|Nov(?:ember)?|Dec(?:ember)?|(?-i:Mar(?:ch)?|MAR(?:CH)?|May|MAY))\b\.?"
# "Sat" and "Sun" are words too ("Midnight Sun"), so they're a day only in capitals, or where a day would stand: before a date or
# a time, by itself, beside a dot or a dash, or after a word such as "since".
LEAD = "".join(rf"|(?<={word} )(?-i:Sat|Sun)" for word in ("since", "updated", "sent", "saved", "seen", "due", "until"))
DAY = (r"(?:Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day|(?-i:Mon|Tues?|Wed|Thu(?:rs?)?|Fri|MON|TUES?|WED|THU(?:RS?)?|FRI|SAT|SUN)"
       rf"|(?-i:Sat|Sun)(?=,?\s(?:at\s)?(?:\d|{MONTH}\s\d)|\s[·•–-]\s)|\A(?-i:Sat|Sun)(?=\W*\Z)|\A(?-i:Sat)(?=,)|(?<=[·•–-] )(?-i:Sat|Sun)(?=\W*\Z){LEAD}")
NTH = r"\d{1,2}(?:st|nd|rd|th)?"
DATE = rf"(?:{NTH}\s{MONTH}|{MONTH}\s{NTH}\b)(?:,?\s\d{{4}}\b)?|\d{{4}}-\d\d-\d\d|\d{{1,2}}/\d{{1,2}}/\d{{2,4}}|\d{{1,2}}\.\d{{1,2}}\.\d{{4}}"
UNIT = r"(?:seconds?|secs?|s|minutes?|mins?|m|hours?|hrs?|h|days?|d|weeks?|wks?|w|months?|mos?|years?|yrs?|y)\b\.?"
SPAN = rf"\d+\s?{UNIT}"
SPELT = r"(?:(?:twenty|thirty|forty|fifty)(?:-\w+)?|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|\w+teen)"
MORE = rf"(?:,|\sand|,\sand)?\s{SPAN}"
# "2 hours" by itself can be how long a thing takes, so it needs its "ago" or its "in", unless it's short, as a running time is: "2 hr, 5 min".
# A list shortens an age to "2h" or "3d". "3D" is a word.
SHORT = r"(?-i:\d+(?:[smhdwy]|(?:mo|yr|wk|hr|min|sec)s?))"
# "Midnight Sun" is a name.
WEEKDAY = r"(?:(?:Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day|(?-i:Mon|Tues?|Wed|Thu(?:rs?)?|Fri|Sat|Sun))"
PART = (rf"(?:this|yesterday|tomorrow|{WEEKDAY})\s(?:morning|afternoon|evening)|(?:last|yesterday|tomorrow|{WEEKDAY})\snight|tonight|noon|midnight(?!\s(?-i:[A-Z]))"
        rf"|(?:last|next|this)\s(?:{WEEKDAY}|weekend)")
AGO = (rf"(?:{SPAN}(?:{MORE}){{0,3}}|(?:an?|half\san|a\sfew|a\scouple\sof|{SPELT})\s{UNIT}|(?:a\s)?moments?)\sago|(?:in\s(?:(?:half\san|a\sfew|a\scouple\sof|{SPELT})\s{UNIT}|{SPAN}(?:{MORE}){{0,3}})|{SPAN}(?:,\s{SPAN}){{1,3}}|\d+\s(?:hr|min|sec)s?\b|{SHORT})(?!\sof\b)"
       rf"|{PART}|just\snow|(?:last|next|this)\s(?:week|month|year)|today|yesterday|tomorrow")
ONE = rf"(?:{CLOCK}|{DATE}|{AGO}|{DAY})(?!\w)"
# A day and its time are one thing, with whatever joins or ends them: "Tuesday 14 April, 2027 at 6:30 PM."
WHEN = re.compile(rf"\b(?:(?:at|on)\s)?{ONE}(?:(?:\s?[,·•–-]\s?|\s)(?:(?:at|on)\s)?{ONE})*[.,;:!?]*", re.I)


def plain(text):
    """A time or a tally changes by itself, so numbers don't make a thing new."""
    return re.sub(r"\d+", "#", " ".join(text.split()))


PAGE = re.compile(r"feel-page (.+) (\d+)(?:\.(?:txt|png))?(?:_\d+_[0-9A-Fa-f-]{36})?\.(txt|png)$")


def inside(a):
    """Whether an export's own folder holds this file: a manifest can come from another run."""
    return pathlib.Path(a["exportedFileName"]).name == a["exportedFileName"]


def pages_only(folder, out):
    """Copies the saved pages, and nothing else a test attached, from an export to `out`. How many files that was.
    With pages already in `out`, from an earlier go, a page saved again replaces its older one and the rest stay."""
    folder, out = pathlib.Path(folder), pathlib.Path(out)
    manifest = folder / "manifest.json"
    tests = json.loads(manifest.read_text()) if manifest.is_file() else []
    kept = [a for test in tests for a in test["attachments"] if PAGE.match(a["suggestedHumanReadableName"]) and inside(a)]
    if kept:
        out.mkdir(parents=True, exist_ok=True)
        for a in kept:
            shutil.copy(folder / a["exportedFileName"], out)
        again, held = {PAGE.match(a["suggestedHumanReadableName"])[1] for a in kept}, out / "manifest.json"
        older = [a for test in json.loads(held.read_text()) for a in test["attachments"]] if held.is_file() else []
        held.write_text(json.dumps([{"attachments": [a for a in older if PAGE.match(a["suggestedHumanReadableName"])[1] not in again] + kept}]))
    return len(kept)


def load(folder):
    """{page: (trees, pictures)}, in the order they were saved."""
    folder, pages = pathlib.Path(folder), {}
    saved = [a for test in json.loads((folder / "manifest.json").read_text()) for a in test["attachments"]]
    for a in sorted(saved, key=lambda a: a.get("timestamp", 0)):
        m = PAGE.match(a["suggestedHumanReadableName"])
        if m and inside(a):
            pages.setdefault(m[1], ({}, {}))[m[3] == "png"][int(m[2])] = folder / a["exportedFileName"]
    if not pages:
        raise SystemExit(f"feel-too-much: {folder} holds no pages: run a test that calls feel.savePages(), then export its attachments")
    return {page: tuple([one[n] for n in sorted(one)] for one in both) for page, both in pages.items()}


def cell(text):
    return " ".join(str(text).split()).replace("|", "\\|")


def numbered(pages, name):
    steps = [(int(m[1]), page) for page in pages if (m := re.match(name + r" (\d+)\b", page, re.I))]
    return [page for _, page in sorted(steps)]


def main_job(pages):
    """The pages saved as "Main job 1: …", in the order of their numbers."""
    return numbered(pages, "main job")


def asked_apart(pages):
    """The pages a newcomer's readers aren't shown with the rest. The job's steps are asked about by themselves, in order;
    among the main screens they would be the same page twice. With nothing else saved, the steps are all they can see."""
    job = main_job(pages)
    return [*job, AFTER] if 1 < len(job) < len(pages.keys() - {AFTER}) else [AFTER]


def more_to_press(now, before):
    """Each page with more to press than it had, and what is new on it."""
    for page in now:
        if page in before:
            things, were = (c["choices"] | c["not_yet"] for c in (now[page], before[page]))
            if len(things) > len(were):  # as many as before is one swapped for another, mostly sample data
                yield page, sorted(things - were)


def unnumbered(pages):
    """The same pages without the step numbers in their names: one step put in the middle renumbers every step after it."""
    out = {}
    for page, c in pages.items():
        name = re.sub(r"(?i)^(main job|first run) \d+\W*", r"\1: ", page)
        out[page if name in out else name] = c
    return out


def quote(text):
    """As code, so an @name or a link in a label stays words."""
    return "`" + " ".join(str(text).split()).replace("`", "'") + "`"


def broke(now, before):
    """A line for each thing wrong after a tap that the last build's pages didn't show."""
    old = {(page, what, name) for page, found in unnumbered(before).items() for what, name in found}
    out = []
    for page, found in unnumbered(now).items():
        by = defaultdict(list)
        for what, name in found:
            if (page, what, name) not in old:
                by[what].append(quote(name))
        out += [f"- **{what}:** {', '.join(names)}, on {quote(page)}" for what, names in by.items()]
    return "\n".join(out)


def grew(now, before):
    """What a person now taps through, or chooses from, that the last build didn't ask of them. Empty when nothing."""
    job, was = main_job(now), main_job(before)
    out = []
    if 1 < len(was) < len(job):
        out.append(f"- **The main job takes more taps: {len(was) - 1} → {len(job) - 1}.** " + " → ".join(quote(re.sub(r"(?i)^main job \d+\W*", "", page) or page) for page in job))
    if len(was) < 2:  # saved for the first time, so every step would look new
        now = {page: c for page, c in now.items() if page not in job}
    now, before = unnumbered(now), unnumbered(before)
    added, gone = ([p for p in a if p not in b and p != AFTER] for a, b in ((now, before), (before, now)))  # Feel saves AFTER by itself
    if added:
        out.append("- **Not among the last build's pages:** " + ", ".join(map(quote, added)) + ". Each may be new, renamed, or only saved for the first time." + (" No longer there: " + ", ".join(map(quote, gone)) + "." if gone else ""))
    out += [f"- **More to press on {quote(page)}:** " + ", ".join(map(quote, things)) for page, things in more_to_press(now, before)]
    return "\n".join(out)


def report(now, before=None, read=None, missed=None, passed=None, wrong="", fits=()):
    out = ["# Is it getting to be too much?", "", "For whoever is building the app; it blocks nothing. A number says what changed, not that a screen is too much.", ""]
    if not any(page.lower().startswith("first run") for page in now):
        out += ["**First run is missing.** Nothing below covers what somebody new meets before the main screens. Save each step with `feel.savePage(\"First run 1: …\")`. An app with no first run has nothing to add.", ""]
    job = main_job(now)
    if len(job) < 2:
        out += ["**The main job is missing.** Nothing below says how many taps it takes, or whether a page on the way is only tapped through. Save the screen the app opens on with `feel.savePage(\"Main job 1: …\")` before any tap, then do the thing most people open the app for and save one after each tap.", ""]
    if fits:
        out += ["## Does the main screen fit?", "", *fits, ""]
    before = before or {}
    def step(page, value):
        new, old = value(now[page]), value(before[page]) if page in before else None
        return f"{new}" if old in (None, new) else f"**{old} → {new}**"
    out += ["| Screen | Screens tall | Choices | Can't use yet | Words |", "|---|---|---|---|---|"]
    for page in now:
        cells = [step(page, f) for f in (lambda c: c["tall"], lambda c: len(c["choices"]), lambda c: len(c["not_yet"]), lambda c: c["words"])]
        out.append(f"| {cell(page)}{'' if page in before or not before else ' (not saved last time)'} | " + " | ".join(cells) + " |")
    if before:
        out += ["", "Bold: last release → now."] + [f"\n**Gone:** {cell(page)}" for page in before if page not in now]
        for page, added in more_to_press(now, before):
            out += ["", f"New things to press on {cell(page)}: " + "; ".join(f"“{cell(a)}”" for a in added)]
    else:
        out += ["", "Nothing to compare with: no pages saved from the last release."]
    if missed is None:
        out += ["", "Pages nobody saved aren't in this report. `--source <the app's folder>` lists them. Words inside a web view, such as a book's, aren't counted."]
    elif missed:
        out += ["", "## Pages nobody saved", "", "The code gives these titles and no saved page shows them, so nothing here covers them. Open each in the test and call `feel.savePage(_:)`. A page whose title is all value, or that has none, can't be listed.", ""]
        out += [f"- {cell(title)} ({where})" for title, where in missed]
    if len(job) > 1:
        taps, was = len(job) - 1, len(main_job(before)) - 1
        counted = f"{taps}, with no earlier main job to compare" if was < 1 else f"{taps}, the same as before" if was == taps else f"**{was} → {taps}**"
        out += ["", "## Taps to finish the main job", "", counted + ", if a screen was saved after each tap: " + " → ".join(cell(re.sub(r"(?i)^main job \d+\W*", "", page) or page) for page in job), ""]
        if passed is None:
            out += ["Could anybody pass one of these with nothing changed on it? `--read` asks three fresh readers."]
        else:
            out += [f"Pages {passed['reads']} fresh readers said most people would only tap through. Each is a question for you, not a fault:", ""] if passed["things"] else [f"None of {passed['reads']} fresh readers named a page people only tap through."]
            for page, said in passed["things"]:
                out += [f"- {len(said)} of {passed['reads']}: **{cell(page)}**"] + [f"  - {cell(x.get('why') or x.get('what') or 'No reason given.')}" + (f" Instead: {cell(x['instead'])}" if x.get("instead") else "") for x in said]
            if passed["things"]:
                out += ["", "**Your answer, before the build goes out** (what you moved, or why the page stays):"]
    if wrong:
        out += ["", "## Covered or moved", "", "Look at these on the saved pictures:", "", wrong]
    places = defaultdict(set)
    for page, c in now.items():
        for e, texts in c["emoji"].items():
            places[e] |= {(page, f"“{cell(t)}”" + (f" in “{cell(holder)}”" if holder else "")) for t, holder in texts}
    many = sorted(((e, p) for e, p in places.items() if len({t for _, t in p}) > 1), key=lambda ep: (-len({t for _, t in ep[1]}), ep[0]))
    out += ["", "## Does each symbol mean one thing?", ""] + (["Every place each one appears. Does it mean the same in all of them?", ""] if many else ["No emoji appears in more than one piece of text. Emoji drawn as pictures can't be read, so look at those yourself."])
    for e, where in many:
        out.append(f"- {e} " + "; ".join(f"{t} ({', '.join(cell(p) for p, x in sorted(where) if x == t)})" for t in sorted({t for _, t in where})))
    if read:
        out += ["", "## What got in a newcomer's way", "", f"{read['reads']} fresh readers saw only the pictures. Each thing is a question for you, not a fault: they name things on calm screens too.", ""]
        out += [f"- {n} of {read['reads']}: {cell(thing)}" for n, thing in read["things"]] or ["- Nothing."]
        out += ["", "**Your answer, before the build goes out** (what you changed, or why you left it):", ""]
    return "\n".join(out)


def sibling(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), pathlib.Path(__file__).with_name(f"{name}.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def readers(pictures, ask):
    with ThreadPoolExecutor(READS) as pool:
        said = [r["in_the_way"] for r in pool.map(lambda _: ask("opus", WALK % len(pictures), *pictures), range(READS))]
    entries = {f"{r}.{n}": f"{x['what']} ({x['why']})" for r, list_ in enumerate(said, 1) for n, x in enumerate(list_, 1)}
    groups = ask("opus", SAME % "\n".join(f"{k}: {v}" for k, v in entries.items()))["groups"] if entries else []
    left, things = dict(entries), []
    for g in groups:
        mine = [k for k in g["entries"] if left.pop(k, None)]
        if mine:
            things.append((len({k.split(".")[0] for k in mine}), g["thing"]))
    # An entry the grouping lost still counts, as its reader wrote it.
    things += [(1, v) for v in left.values()]
    return {"reads": READS, "things": sorted(things, key=lambda t: -t[0])}


def tapped_through(steps, ask):
    """[(page, what each reader said)], most named first. `steps` is [(page, its pictures from top to end)], in order."""
    pages, found = [page for page, _ in steps], defaultdict(list)
    shown, at = [], 0
    for n, (_, pictures) in enumerate(steps, 1):
        shown.append(f"step {n} in screenshot {at + 1}" + (f" to {at + len(pictures)}" if len(pictures) > 1 else ""))
        at += len(pictures)
    with ThreadPoolExecutor(READS) as pool:
        for said in pool.map(lambda _: ask("opus", JOB % (at, ", ".join(shown)), *(p for _, pictures in steps for p in pictures)), range(READS)):
            once = {str(x.get("step")).strip(): x for x in said.get("tapped_through") or [] if isinstance(x, dict)}
            for n, x in once.items():
                if n.isdecimal() and 1 < (n := int(n)) < len(pages):  # never where the job starts or ends
                    found[pages[n - 1]].append(x)
    return {"reads": READS, "things": sorted(found.items(), key=lambda f: (-len(f[1]), pages.index(f[0])))}


def selftest():
    def tree(*rows, window="{{0.0, 0.0}, {400.0, 800.0}}"):
        return "\n".join([f"Window (Main), 0x1, {window}", *rows, "Path to element:", "Button, 0x9, {{0.0, 0.0}, {9.0, 9.0}}, label: 'ignored'"])
    def row(kind, y, label, depth=8, more="", h=40.0):
        return f"{' ' * depth}{kind}, 0x2, {{{{0.0, {y}}}, {{100.0, {h}}}}}, label: '{label}'{more}"
    page, scroll = "  Other, 0x3, {{0.0, 0.0}, {400.0, 800.0}}", "    ScrollView, 0x4, {{0.0, 0.0}, {400.0, 800.0}}"
    bar = ["    TabBar, 0x5, {{0.0, 700.0}, {400.0, 100.0}}", row("Button", 710.0, "Me")]
    top = tree(page, scroll, row("Button", 100.0, "Save"), row("StaticText", 700.0, "🔥 7 days in a row"), *bar)
    end = tree(page, scroll, row("StaticText", 100.0, "🔥 7 days in a row"), row("Button", 600.0, "Early bird 🔥, not yet"), row("Button", 700.0, "Sign out", more=", Disabled"), *bar)
    c = count([top, end])
    assert c["tall"] == 1.7 and c["choices"] == {"Save"} and c["not_yet"] == {"Early bird 🔥, not yet", "Sign out"} and c["words"] == 6, c
    sheet = count([tree(page, row("Button", 100.0, "Behind"), "  Other, 0x6, {{0.0, 400.0}, {400.0, 400.0}}", row("Button", 500.0, "Send", 6))])
    assert sheet["choices"] == {"Send"}, sheet
    # A label can hold an apostrophe, and "Disabled" in a label is a word.
    odd = count([tree(page, row("Button", 100.0, "It's Disabled, really", more=", identifier: 'x'"))])
    assert odd["choices"] == {"It's Disabled, really"}, odd
    text = report({"Me": c, "Send": sheet}, {"Me": count([top])})
    assert "| Me | **1.0 → 1.7** | 1 | **0 → 2** | 6 |" in text or "| Me | **0.9 → 1.7**" in text, text
    assert "| Send (not saved last time) |" in text and "New things to press on Me: “Early bird 🔥, not yet”; “Sign out”" in text, text
    assert "First run is missing" in text and "First run is missing" not in report({"First run 1: Add a pal": c}), text
    swap = lambda name: {"Me": count([tree(page, row("Button", 100.0, name))])}
    assert "New things" not in report(swap("More for Felix"), swap("More for Josh"))
    # The same page, saved later in the day and the week, says as much. Buttons are still told apart by their day.
    when = lambda kind, *names: count([tree(page, *(row(kind, 100.0 + 50 * n, name) for n, name in enumerate(names)))])
    assert when("StaticText", "Frozen since 9:05\u202fam", "Yesterday", "Tuesday")["words"] == when("StaticText", "Frozen since 14:05:10", "Today", "Today")["words"] == 2
    # Whatever a time turns into later, the count holds (#724), by itself and in a line.
    for later in ("Yesterday", "Today at 18:30", "18:30", "9:05 a.m.", "Tue", "Wed", "Wed, Apr 15", "Sat, Apr 18", "Sun, Apr 18 at 6:30 PM", "TUE, APR 14", "Sat, 9:05 AM", "Tuesday 14 April", "2 hours ago", "two hours ago",
                  "an hour ago", "5m ago", "1 hour, 5 minutes ago", "2 hr, 5 min", "in 2 hours", "in 2 hours, 5 minutes", "in two hours", "thirteen minutes ago", "twenty-three minutes ago", "12 sec", "just now", "last week", "April 14, 2027", "Apr 14", "May 5", "5 May 2027", "March 14 at 6:30\u202fPM",
                  "14 April at 6:30 PM", "Tuesday, April 14, 2027 at 6:30 PM", "4/14/27", "2027-04-14", "This morning", "yesterday evening", "Tonight", "last night", "Last Tuesday", "next Fri", "this weekend", "Tuesday morning", "Tue morning", "Friday night", "Sat night", "2 mins", "This week", "last month", "Noon", "midnight",
                  "2h", "3d", "45m", "1hr", "2hrs", "45mins", "2wks", "2h 5m", "3mo", "a few minutes ago", "half an hour ago", "a moment ago", "in a few minutes"):
        for line in ("%s", "Frozen since %s", "Frozen since %s until noon", "Sent %s by Josh", "Saved %s."):
            assert when("StaticText", line % later)["words"] == when("StaticText", line % "9:05 AM")["words"], line % later
    for line in ("%s", "Frozen since %s until noon", "Updated %s", "Notes · %s", "%s · Notes", "Saved %s."):  # in the middle of a line, "Sun" can be the sun
        assert when("StaticText", line % "Sat")["words"] == when("StaticText", line % "Sun")["words"] == when("StaticText", line % "9:05 AM")["words"], line
    # Words that only look like a time still count.
    for said in ("May I", "2 hours of sun", "in 2 hours of sun", "You may 5 times", "Only 14 may join", "Sun and Sat", "Out in the Sun", "Midnight Sun", "Sun, sea and sand", "Sat down by Josh", "March on", "7 days in a row", "Money", "Second to none", "Augusta 14",
                 "a day", "Now", "Sign in as Josh", "Sign in and start reading", "Zoom in and out", "Learn in a second language", "Learn a song in a week",
                 "Good morning", "Morning pages", "The last one", "Midnight Blue", "3D view", "2h of sun", "This is next", "Afternoon tea"):
        assert when("StaticText", said)["words"] == len(said.split()), said
    assert when("Button", "Save", "Monday", "Friday")["choices"] == {"Save", "Monday", "Friday"}
    book = count([tree(page, row("StaticText", 100.0, "Your Page"), row("StaticText", 0.0, "turn wait", h=1.3), row("Button", 0.0, "probe", h=1.3),
                       "    WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", row("StaticText", 200.0, "a whole chapter"), row("Link", 300.0, "Notes"))])
    assert book["words"] == 2 and book["choices"] == {"Notes"}, book
    behind = ["    WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", *(row("StaticText", 100.0 + 50 * n, f"line {'abcdefgh'[n]}") for n in range(8))]
    card = [tree(page, *behind, scroll, row("Button", y, "Top"), row("Button", y + 500.0, "Middle"), *([row("Button", 700.0, "Last")] if y < 0 else [])) for y in (100.0, -300.0)]
    assert count(card)["tall"] == 1.4, count(card)
    site = [tree(page, "    WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", row("StaticText", y, "a site"), row("StaticText", 700.0, "its end" if y < 0 else "its middle"), scroll, row("Button", 100.0, "Stays")) for y in (100.0, -300.0)]
    assert count(site)["tall"] == 1.4, count(site)
    # An article under the app's own title scrolls with it, but for a rounded tenth of a point.
    article = [tree(page, scroll, row("Button", 100.3 - by, "Title"), "      WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", row("StaticText", 150.0 - by + 0.1 * (by > 0), "a start"), *([row("StaticText", 700.0, "an end")] if by else [])) for by in (0, 300.3)]
    assert count(article)["tall"] == 1.3, count(article)
    # A card over a book that never scrolls is one screen, however low the book gives its place, and a list is as long as its rows.
    low = count([tree(page, scroll, row("Button", 100.0, "Save"), "    WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", row("StaticText", 860.0, "a chapter's last line"))])
    assert low["tall"] == 1.0, low
    rows = count([tree(page, scroll, "      Other, 0x8, {{0.0, 0.0}, {400.0, 5000.0}}", row("Button", 100.0, "Chapter I"), row("Button", 1160.0, "Chapter II"))])
    assert rows["tall"] == 1.5, rows
    # A tall picture at the end is page, named or not, and so is a web view when no look shares anything with the one before.
    photo = [tree(page, scroll, row("Button", 100.0 - by, "Save"), row("Image", 200.0 - by, "", h=1200.0)) for by in (0, 600.0)]
    assert count(photo)["tall"] == 1.8, count(photo)
    lost = [tree(page, "    WebView, 0x7, {{0.0, 0.0}, {400.0, 800.0}}", row("StaticText", 1000.0 * n, name)) for n, name in enumerate(("a start", "an end"))]
    assert count(lost)["tall"] == 2.3, count(lost)
    tiles = count([tree(page, row("Other", 100.0, "day streak: 30"), row("StaticText", 110.0, "🔥", 10), row("Button", 200.0, "Regulars, not yet"), row("StaticText", 210.0, "🔥", 10), row("StaticText", 400.0, "🔥"))])
    said = report({"Me": tiles})
    assert "- 🔥 “🔥” (Me); “🔥” in “Regulars, not yet” (Me); “🔥” in “day streak: #” (Me)" in said, said
    assert "- 🔥 “Early bird 🔥, not yet” (Me); “🔥 # days in a row” (Me)" in text, text
    def ask(model, words, *pictures):
        if pictures:
            return {"in_the_way": [{"what": "SEND doesn't send", "why": "it opens a sheet"}]}
        return {"groups": [{"thing": "SEND | opens a sheet.", "entries": ["1.1", "2.1", "2.1", "9.9"]}]}
    said = readers(["a.png"], ask)
    assert said["things"] == [(2, "SEND | opens a sheet."), (1, "SEND doesn't send (it opens a sheet)")], said
    assert "- 2 of 3: SEND \\| opens a sheet." in report({"Me": c}, read=said)
    walk = {f"Main job {n}: {name}": c for n, name in ((10, "Sent"), (2, "Who gets it"), (1, "Wheel"))}
    assert main_job(walk) == ["Main job 1: Wheel", "Main job 2: Who gets it", "Main job 10: Sent"], main_job(walk)
    short = {"Main job 1: Wheel": c, "Main job 2: Sent": c}
    assert "The main job is missing" in report({"Me": c}) and "The main job is missing" not in report(walk)
    assert "**2 → 1**, if a screen was saved after each tap: Wheel → Sent" in report(short, walk), report(short, walk)
    more = grew(walk | {"Me": c, "Pals": c}, short | {"Me": count([top])})
    assert more == "- **The main job takes more taps: 1 → 2.** `Wheel` → `Who gets it` → `Sent`\n- **Not among the last build's pages:** `Main job: Who gets it`, `Pals`. Each may be new, renamed, or only saved for the first time.\n- **More to press on `Me`:** `Early bird 🔥, not yet`, `Sign out`", more
    # A step swapped for a fuller one, and more to press on a step that was renumbered, are both seen.
    other = grew({"Main job 1: Wheel": c, "Main job 2: Who": c}, short)
    assert "`Main job: Who`" in other and "No longer there: `Main job: Sent`." in other and "more taps" not in other, other
    assert "- **More to press on `Main job: Sent`:** `Early bird" in grew(walk, short | {"Main job 2: Sent": count([top])})
    assert "**More to press on `Me`:** `Ask @ada [x](y)`" in grew({"Me": count([tree(page, row("Button", 100.0, "Ask @ada [x](y)"))])}, {"Me": count([tree(page)])})
    # Fewer taps, one thing swapped for another, more words, or a main job saved for the first time is no growth.
    assert not grew(short, walk) and not grew(swap("More for Felix"), swap("More for Josh")) and not grew(walk, {}) and not grew({"Me": c}, {"Me": c | {"words": 1}})
    # Only after a tap (#631): a card's button left behind the tab bar, and a page that jumps with nothing put in to move it.
    look = lambda *rows: tree(page, scroll, *rows, *bar)
    calm = [row("StaticText", 100.0, "Pick one"), row("Button", 300.0, "Send"), row("Button", 400.0, "To all"), row("Button", 500.0, "Edit")]
    assert covered([look(*calm, row("Button", 690.0, "Not now 2"))]) == ["Not now #"]
    assert not covered([look(*calm, row("Button", 650.0, "Not now"))]), "it clears the bar"
    assert not covered([look(*calm, row("Button", 690.0, "Not now")), look(row("Button", 640.0, "Not now"))]), "scrolling brings it out"
    assert not covered([look(row("Button", 690.0, "Not now"), row("StaticText", 850.0, "More"))]), "its end was never reached"
    assert not covered([look(row("Button", 200.0, "Chuck one", h=550.0))]), "most of it shows"
    assert not covered([tree(page, *bar, row("Button", 720.0, "Undo"))]), "it is drawn over the bar"
    assert not covered([tree(page, row("Button", 720.0, "Next"))]), "there is no bar"
    late = [*calm[:2], row("Button", 420.0, "To all"), row("Button", 520.0, "Edit")]
    assert shifted([look(*calm)], [look(*late)]) == [("To all", 20), ("Edit", 20)]
    assert shifted([look(*late)], [look(*calm)]) == [("To all", -20), ("Edit", -20)]
    assert not shifted([look(*calm)], [look(*calm, row("StaticText", 600.0, "Sent"))]), "nothing moved"
    assert not shifted([look(*calm)], [look(*calm[:2], row("StaticText", 400.0, "New row", h=20.0), *late[2:])]), "a row was put in"
    assert not shifted([look(*calm[:2], row("StaticText", 400.0, "Old row", h=20.0), *late[2:])], [look(*calm)]), "a row was taken out"
    assert shifted([look(*calm)], [look(*late, row("StaticText", 600.0, "New row"))]), "a row put in further down moves nothing above it"
    assert not shifted([look(*calm)], [look(row("StaticText", 100.0, "Sent"), row("Button", 420.0, "To all"), row("Button", 500.0, "Done"))]), "another page"
    assert not shifted([look(*calm)], [look(*(row(kind, y - 50.0, name) for kind, y, name in (("StaticText", 100.0, "Pick one"), ("Button", 300.0, "Send"), ("Button", 400.0, "To all"), ("Button", 500.0, "Edit"))))]), "it scrolled"
    # Each of these moves for a reason, or is another page.
    text, button = (lambda y, name, h=40.0: row("StaticText", float(y), name, h=h)), (lambda y, name, h=40.0: row("Button", float(y), name, h=h))
    for why, a, b in (
            ("a title over the page stayed as it scrolled", [text(300, "Hi"), text(360, "Fine"), text(420, "Lunch?")], [text(240, "Hi"), text(300, "Fine"), text(360, "Lunch?"), text(420, "Yes")]),
            ("the words above took a second line", [text(100, "Title"), text(200, "Ready", 20.0), *calm[2:]], [text(100, "Title"), text(200, "Sent to Josh and Ada", 40.0), *late[2:]]),
            ("the box above grew", [text(100, "Title"), row("TextView", 200.0, "Note"), *calm[2:]], [text(100, "Title"), row("TextView", 200.0, "Note", h=60.0), *late[2:]]),
            ("a second Milk was put in", [text(100, "List"), text(150, "Milk"), button(200, "Add"), button(250, "Done")], [text(100, "List"), text(150, "Milk"), text(200, "Milk"), button(250, "Add"), button(300, "Done")]),
            ("a spinner came", [*calm[:2], *calm[2:]], [*calm[:2], row("ActivityIndicator", 350.0, "In progress", h=20.0), *late[2:]]),
            ("the one that was ticked went last", [text(100, "To do"), *(button(150 + 50 * i, n) for i, n in enumerate(("Milk", "Eggs", "Tea")))], [text(100, "To do"), *(button(150 + 50 * i, n) for i, n in enumerate(("Eggs", "Tea", "Milk")))]),
            ("it is kept in the middle, and got a line", [button(70, "Back"), text(300, "All set"), text(350, "Pick one"), button(400, "Go")], [button(70, "Back"), text(275, "All set"), text(325, "Pick one"), text(375, "Saved"), button(425, "Go")]),
            ("the next step has the same buttons", [button(70, "Back"), text(200, "Your name"), text(250, "So pals know you"), button(300, "Later"), button(600, "Go on")], [button(70, "Back"), text(200, "Your photo"), text(250, "Optional"), button(300, "Later"), button(660, "Go on")])):
        bar_at_top = ["    NavigationBar, 0x4, {{0.0, 62.0}, {402.0, 54.0}}, identifier: 'P'", row("StaticText", 70.0, "Pals", h=20.0, depth=6)] if "title over" in why else []
        assert not shifted([tree(page, *bar_at_top, scroll, *a, *bar)], [tree(page, *bar_at_top, scroll, *b, *bar)]), why
    left = lambda y, n: look(*calm[:2], text(300 + y, f"{n} left"), button(350 + y, "Row 1"), button(400 + y, "Row 2"))
    assert shifted([left(100, 3)], [left(130, 2)]) == [("# left", 30), ("Row #", 30)], "a tally that changed is no reason to move"
    assert not covered([look(*calm, row("Button", 655.0, "Not now"))]), "its middle can be pressed"
    assert not covered([look(*calm, row("Button", 690.0, "Not now"), "    Keyboard, 0x7, {{0.0, 540.0}, {402.0, 334.0}}")]), "the keyboard is up"
    hid = "Behind the tab bar, where nobody can press it"
    assert broke({"Main job 2: Sent": [(hid, "Not now"), (hid, "Ask @ada")]}, {}) == f"- **{hid}:** `Not now`, `Ask @ada`, on `Main job: Sent`"
    assert not broke({"Main job 3: Sent": [(hid, "Not now")]}, {"Main job 2: Sent": [(hid, "Not now")]}), "the last build had it, and it was told then"
    # The main screen on the smallest phone (#736): Poopalz's wheel shrank to fit a question and a card about the same poo, and still didn't.
    at = lambda kind, y, h, name, id="", x=20.0, w=300.0, depth=8: f"{' ' * depth}{kind}, 0x2, {{{{{x}, {y}}}, {{{w}, {h}}}}}, identifier: '{id}', label: '{name}'"
    wheel = lambda side, by=0.0: [at("Button", 100.0 - by, 60.0, "Send", "wheel.drop", 100.0, 100.0), at("Other", 60.0 - by, side, "Poo wheel", "wheel", 20.0, side)]
    # Its own words: the card says "just now" where the question gives the time.
    asks = lambda by=0.0: [at("Button", 400.0 - by, 30.0, "How was the 08:54 one?", "wheel.howWasIt", 120.0, 200.0), at("Button", 500.0 - by, 340.0, "You, dropped a splash · just now", "cover.newest", 20.0, 250.0)]
    begun, done = fit([look(*wheel(300.0))]), fit([look(*wheel(244.0), *asks()), look(*wheel(244.0, 140.0), *asks(140.0))])
    assert (begun["past"], begun["rows"], done["past"], done["rows"]) == (0, 0, 140, 0), (begun, done)
    duo = {"Main job 1: The wheel": begun, "Main job 2: Sent": begun, AFTER: done}
    said, new = main_screen(duo, {}, {"Main job 1: The wheel": begun})
    assert new == ["- **`The wheel` doesn't fit a shut iPhone Duo after its main job.** About a fifth of a screen is cut off.",
                   "  - On it: `Send`, `Poo wheel`, `How was the 08:54 one?`, `You, dropped a splash · just now`.", "  - Smaller than when the app opens: `Poo wheel`.",
                   "  - Both about what was just done: `How was the 08:54 one?` and `You, dropped a splash · just now`."], new
    assert said == ["- `The wheel` fits a shut iPhone Duo when the app opens.", *new], said
    assert main_screen(duo | {AFTER: begun}, {})[0] == ["- `The wheel` fits this phone, before and after its main job."]
    # Growing into it is told, and so is more of it. As it was in the last build is only in the report.
    assert "It fitted in the last build." in main_screen(duo, duo | {AFTER: begun})[1][0] and "It's worse than in the last build." in main_screen(duo, duo | {AFTER: done | {"past": 100}})[1][0]
    again = main_screen(duo, duo)
    assert not again[1] and "It was like this in the last build too." in again[0][1], again
    assert "Smaller than on a bigger phone: `Poo wheel`" in str(main_screen({"Main job 1: The wheel": fit([look(*wheel(120.0), *asks()), look(*wheel(120.0, 140.0), *asks(140.0))])}, {}, duo)[1])
    assert "wasn't saved on a shut iPhone Duo" in main_screen({"Settings": done}, {}, duo)[0][0], "the next screen isn't judged in its place"
    listed = [look(*(at("Button", 100.0 + 90 * n - by, 80.0, f"Recipe {'abcdefghij'[n]}") for n in range(10))) for by in (0, 250.0)]
    said, new = main_screen({"Feed": fit(listed)}, {})
    assert not new and "It looks like a list" in said[0] and "`Recipe a`" in said[1], said
    assert "**`Feed` doesn't fit" in str(main_screen({"Feed": fit(listed)}, {"Feed": begun})[1]), "rows on a page that fitted without them are no list"
    assert "after its main job" in str(main_screen({"Main job 1: The wheel": begun, "Main job 2: Sent": begun, AFTER: fit(listed)}, {})[1]), "nor when the main job put them there"
    home = lambda n, *card: fit([look(*(at("Button", 100.0 + 60 * i - by, 50.0, f"Room {'abcdefgh'[i]}") for i in range(n)), *(at("Other", 700.0 - by, 200.0, c, w=200.0) for c in card)) for by in ((0, 100.0) if card or n > 5 else (0,))])
    assert "**`Home` doesn't fit" in str(main_screen({"Main job 1: Home": home(4), "Main job 2: Sent": begun, AFTER: home(4, "You sent it")}, {})[1]), "the same rows, and a card"
    assert not main_screen({"Main job 1: Home": home(4), "Main job 2: Sent": begun, AFTER: home(8)}, {})[1], "a list got longer"
    assert alike([[("Tea", 50), ("Water", 50), ("Water", 50)], [("Water", 50), ("Beer", 50)]]) == 4, "two rows can have one name"
    assert alike([[(n, 60) for n in "abcd"] + [("You sent it", 340)]]) == 4, "a card as wide as the rows is no row"
    feed = [("Ada: hi", 60), ("Sam: a photo", 250), ("Ana: ok", 60), ("Lee: a photo", 250)]
    assert (alike([feed]), alike([feed + [("Bo: hey", 60)]])) == (4, 5), "a list of short and tall rows never loses one by gaining one"
    table = fit([look(at("Table", 100.0, 700.0, "", x=0.0, w=400.0), *(at("StaticText", 100.0 + 90 * n - by, 80.0, f"Pal {'abcdefghij'[n]}", depth=10) for n in range(10))) for by in (0, 250.0)])
    assert main_screen({"Pals": table}, {"Pals": begun}) == (["- `Pals` is a list, so it wasn't judged."], [])
    lines = lambda *tops: fit([look(*(at("StaticText", top - by, 20.0, f"Line {'abcdefgh'[n]}") for n, top in enumerate(tops))) for by in (0, 60.0)])
    assert lines(*range(100, 900, 100))["rows"] and not lines(100, 130, 300, 340, 600, 850)["rows"], "text evenly spaced is a list"
    article = lambda words: fit([look(*(at("StaticText", 100.0 + 205 * n + 9 * n * n - by, 200.0, " ".join([f"Part {'abcd'[n]}"] * (words // 2))) for n in range(4))) for by in (0, 250.0)])
    assert article(60)["rows"] and not article(2)["rows"], "one tall letter is no article"
    home = begun | {"past": begun["high"] * 0.6}
    said, new = main_screen({"Kitchen": home}, {})
    assert not new and "more than half a screen past the end when the app opens" in said[0] and "On it" in said[1], said
    # Something shows each of these was meant to fit, so being much too long is no excuse.
    nearly = begun | {"past": 100}
    for was, big in (({"Kitchen": begun}, None), ({"Kitchen": nearly}, None), ({}, {"Kitchen": begun})):
        assert "doesn't fit" in str(main_screen({"Kitchen": home}, was, big)[1]), (was, big)
    assert "doesn't fit" in str(main_screen({"Main job 1: The wheel": begun, AFTER: home}, {})[1])
    assert "wasn't checked after its main job" in main_screen({k: v for k, v in duo.items() if k != AFTER}, {})[0][0] + main_screen({k: v for k, v in duo.items() if k != AFTER}, {})[0][1]
    steps = {"Main job 1: The wheel": begun, "Main job 2: Sent": begun}
    assert "wasn't checked after its main job" in "".join(main_screen({"Main job 1: The wheel": begun}, {}, steps)[0]), "the Duo's run stopped at step 1"
    assert "doesn't fit" in str(main_screen(steps | {"Main job 1: The wheel": begun | {"rows": 9, "past": 100}, AFTER: done}, {})[1]), "a list at first, too much after"
    assert main_screen({"First run 1: Hello": done}, {}) == ([], []) and AFTER not in grew({AFTER: c, "Me": c}, {"Me": c})
    pair = lambda a, b, depth=8, w=300.0: same_thing(fit([look(*(["        Other, 0x2, {{20.0, 90.0}, {300.0, 100.0}}"] if depth > 8 else []), at("StaticText", 100.0, 30.0, a, depth=depth), at("StaticText", 140.0, 30.0, b, w=w, depth=depth))])["things"])
    assert pair("Your pals are here now", "So your pals are here", w=200.0) == [("the same thing", "Your pals are here now", "So your pals are here")]
    assert not pair("Your pals are here now", "So your pals are here", 10, 200.0), "one box says both"
    assert not pair("Your pals are here now", "So your pals are here"), "two rows of one list"
    assert not pair("Bread, milk, eggs, tea", "Buy bread, milk, eggs, tea", w=200.0), "a list of things is no sentence"
    assert pair("Standup is at 9:30", "Your standup, 9:30 AM", w=200.0) == [] and pair("Standup is at 9:30", "Your standup, 9:30", w=200.0) == [("9:30", "Standup is at 9:30", "Your standup, 9:30")]
    for a, b in (("Standup is at 9:30", "Ada wrote, 9:30"), ("Lunch with Sam at 12:00", "Call with Ana at 12:00"), ("Latte from Bean, 3.50", "Mocha by Bean, 3.50")):
        assert not pair(a, b, w=200.0), "a time, a small word or a price is shared by chance"
    earlier = fit([look(at("Button", 400.0, 30.0, "How was the 07:10 one?", "wheel.howWasIt", 120.0, 200.0))])["things"]
    assert same_thing(done["things"], earlier)[0][0] == "what was just done", "the question was there, about another"
    assert len(fit([look(at("Button", 100.0, 40.0, "Room 1", "room"), at("Button", 200.0, 40.0, "Room 2", "room"))])["things"]) == 2
    assert asked_apart(steps | {AFTER: done}) == [AFTER] and len(asked_apart(steps | {AFTER: done, "Me": c})) == 3, "with only the job saved, its steps are shown"
    named = lambda *screens: lambda *_: {"tapped_through": [{"step": s, "what": "w", "why": "All set.", "instead": "On the wheel."} for s in screens]}
    steps = [(page, ["a.png"]) for page in main_job(walk)]
    passed = tapped_through(steps, named(0, 1, 2, "2", 3, 9, None))
    assert [(page, len(said)) for page, said in passed["things"]] == [("Main job 2: Who gets it", 3)], passed
    assert "- 3 of 3: **Main job 2: Who gets it**\n  - All set. Instead: On the wheel." in report(walk, passed=passed), report(walk, passed=passed)
    assert "\n  - No reason given." in report(walk, passed=tapped_through(steps, lambda *_: {"tapped_through": [{"step": "2"}, "2"]}))
    sent = []
    tapped_through([("Main job 1: Wheel", ["a.png", "b.png"]), ("Main job 2: Sent", ["c.png"])], lambda _, prompt, *pictures: sent.append((prompt, pictures)) or {})
    assert "step 1 in screenshot 1 to 2, step 2 in screenshot 3" in sent[0][0] and sent[0][1] == ("a.png", "b.png", "c.png"), sent
    assert "2, with no earlier main job to compare" in report(walk) and "2, the same as before" in report(walk, walk)
    assert "None of 3 fresh readers named" in report(walk, passed=tapped_through(steps, named()))
    with tempfile.TemporaryDirectory() as root:
        shots, out = pathlib.Path(root, "shots"), pathlib.Path(root, "pages")
        shots.mkdir()
        assert pages_only(shots, out) == 0 and not out.exists()
        for name in ("a.txt", "a.png", "video.mp4"):
            (shots / name).write_text(name)
        saved = lambda name, file: {"suggestedHumanReadableName": name, "exportedFileName": file}
        (shots / "manifest.json").write_text(json.dumps([{"attachments": [saved("feel-page Me 0.txt", "a.txt"), saved("feel-page Me 0.png", "a.png"), saved("Screen Recording.mp4", "video.mp4"), saved("feel-page Me 1.png", "../a.png")]}]))
        assert pages_only(shots, out) == 2 and sorted(f.name for f in out.iterdir()) == ["a.png", "a.txt", "manifest.json"]
        assert list(load(out)) == ["Me"]
        (shots / "manifest.json").write_text(json.dumps([{"attachments": [saved("feel-page Pals 0.txt", "a.txt")]}]))
        assert pages_only(shots, out) == 1 and list(load(out)) == ["Me", "Pals"], "a second go keeps the first go's other pages"
    with tempfile.TemporaryDirectory() as root:
        pathlib.Path(root, "App.swift").write_text("""
            func appBar(_ title: String, pushed: Bool = false) -> some View { navigationTitle(title) }
            Me().appBar("Me"); Log().appBar("Your log", pushed: true) // .navigationTitle("A comment")
            Form().navigationTitle(isNew ? "New" : "Edit"); Pal().navigationTitle("Pal \\(name ?? "x")"); Any().navigationTitle(name)
            Page().ouroSheet(isPresented: $on, title: "Help", closeLabel: "Close Help")
        """)
        pathlib.Path(root, "AppTests").mkdir()
        pathlib.Path(root, "AppTests", "T.swift").write_text('x.navigationTitle("In a test")')
        shown = tree("  NavigationBar, 0x7, {{0.0, 0.0}, {400.0, 50.0}}, identifier: 'Me'", page, row("Button", 100.0, "Your log"), row("StaticText", 100.0, "Your log", 10), row("StaticText", 200.0, "Edit"))
        missed = unsaved(root, [shown])
        assert [t for t, _ in missed] == ["“Your log”", "“Pal …”", "“Help”"] and missed[0][1] == "App.swift:3", missed
        assert "- “Your log” (App.swift:3)" in report({"Me": c}, missed=missed) and "nobody saved" not in report({"Me": c}, missed=[])
    print("feel-too-much: self-test passed")


def main(words):
    if words[:1] == ["--pages"] and len(words) == 3:
        print(f"feel-too-much: {pages_only(*words[1:])} saved pictures and trees kept")
        return
    if words == ["--selftest"]:
        return selftest()
    named, small_before = {}, []
    while "--small-before" in words[:-1]:
        at = words.index("--small-before")
        small_before, words = [*small_before, words[at + 1]], words[:at] + words[at + 2:]
    for option in ("--source", "--grew", "--small"):
        if option in words[:-1]:
            at = words.index(option)
            named[option], words = words[at + 1], words[:at] + words[at + 2:]
    source = named.get("--source")
    read, folders = "--read" in words, [w for w in words if w != "--read"]
    if len(folders) not in (1, 2) or any(f.startswith("-") for f in folders):
        raise SystemExit(__doc__)
    if source and not pathlib.Path(source).is_dir():
        raise SystemExit(f"feel-too-much: there is no folder {source}")
    pages = [load(f) for f in folders]
    counts = [{page: count([t.read_text(errors="replace") for t in trees]) for page, (trees, _) in one.items()} for one in pages]
    said = passed = None
    if read:
        ask, job = sibling("feel-say-back").ask, main_job(pages[0])
        # The job's steps are asked about by themselves, in order; among the main screens they would be the same page twice.
        # A lone step has no job to be read in, and with nothing else saved the steps are all a newcomer's reader can see.
        apart = asked_apart(pages[0])
        said = readers([p for page, (_, pictures) in pages[0].items() if page not in apart for p in pictures], ask)
        if len(job) > 1:
            passed = tapped_through([(page, pages[0][page][1]) for page in job], ask)
    missed = unsaved(source, [t.read_text(errors="replace") for trees, _ in pages[0].values() for t in trees]) if source else None
    # A page whose saving stopped early may have stopped with its last button still under the bar.
    wrong = [{} if pathlib.Path(f, "partial").exists() else after_a_tap(one) for f, one in zip(folders, pages)]
    def fits(folder_pages):
        return {page: fit([t.read_text(errors="replace") for t in trees]) for page, (trees, _) in folder_pages.items() if trees and (page == AFTER or not page.lower().startswith("first run"))}
    if "--small" in named:
        # Newest first: each page is compared with the last run that saved it, as a run that failed may lack some.
        earlier = {page: one for folder in reversed(small_before) for page, one in load(folder).items()}
        screen = main_screen(fits(load(named["--small"])), fits(earlier), fits(pages[0]))
    else:
        screen = main_screen(fits(pages[0]), fits(pages[1]) if len(pages) > 1 else {})
    if "--grew" in named:
        lines = ["\n".join(screen[1]), broke(wrong[0], wrong[1] if len(wrong) > 1 else {}), grew(*counts) if len(counts) > 1 else ""]
        pathlib.Path(named["--grew"]).write_text("\n".join(filter(None, lines)))
    print(report(*counts, read=said, missed=missed, passed=passed, wrong=broke(wrong[0], {}), fits=screen[0]))


if __name__ == "__main__":
    main(sys.argv[1:])
