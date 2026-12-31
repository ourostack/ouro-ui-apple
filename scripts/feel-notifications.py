"""Tells an app that handles notifications when no test taps one, and names code that iOS 27 closes the app for (#664).

    python3 -I scripts/feel-notifications.py <the app's folder>
    python3 -I scripts/feel-notifications.py --selftest

It reads the Swift source for a `UNUserNotificationCenterDelegate` and for a call to Ouro Feel's `notificationOpens`, and
writes Markdown for a job's summary, and a warning GitHub shows on the run. It never fails a run. An `async` delegate method that
isn't on the main actor calls UIKit back off the main thread, which stops the app on iOS 27, so each that isn't marked `@MainActor`,
itself or by its type, is named with the form that doesn't. Apple doesn't document which thread a marked one answers on.
"""
import contextlib
import io
import os
import re
import sys
import tempfile

SKIP = {".build", ".git", "build", "Build", "DerivedData", "Pods", "Carthage", "SourcePackages", "node_modules"}
ASYNC = re.compile(r"\b(didReceive\s+\w+\s*:\s*UNNotificationResponse|willPresent\s+\w+\s*:\s*UNNotification)\s*,?\s*\)\s*async\b")
MODIFIERS = re.compile(r"(?:(?:@\w+|public|open|internal|package|private|fileprivate|final|override|nonisolated|dynamic)(?:\([^)]*\))?\s+)*\Z")


TYPE = re.compile(r"\b(class|struct|enum|extension)\s+(?!func\b|var\b|let\b)([\w.]+)[^{}]*\Z")
MARKED = re.compile(r"@MainActor\s+(?:(?:@\w+|public|open|internal|package|private|fileprivate|final)(?:\([^)]*\))?\s+)*class\s+(\w+)")


def on_main(text, at, marked):
    """Whether the method whose parameters hold `at` is `@MainActor`, by itself or by its type. `marked` names the app's
    classes that are, whose extensions are too."""
    start = text.rfind("func ", 0, at)
    # Only what is written on this method: a property above it can be `@MainActor` by itself.
    own = MODIFIERS.search(text[:start]).group()
    if "@MainActor" in own or "nonisolated" in own:
        return "@MainActor" in own
    depth = 0
    for brace in re.finditer(r"[{}]", text[:start][::-1]):
        depth += 1 if brace.group() == "}" else -1
        if depth < 0:
            before = text[:start - brace.end()]
            kind = TYPE.search(before)
            return bool(kind) and (kind.group(2).split(".")[-1] in marked or "@MainActor" in MODIFIERS.search(before[:kind.start()]).group())
    return False


def code(text):
    """The source with its comments blanked, line numbers kept."""
    return re.sub(r"//[^\n]*|/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group()), text, flags=re.S)


def report(root):
    delegates, waits, tapped, marked, sources = [], [], False, set(), []
    for folder, folders, files in os.walk(root):
        folders[:] = sorted(f for f in folders if f not in SKIP)
        for name in sorted(files):
            if not name.endswith(".swift"):
                continue
            path = os.path.join(folder, name)
            with open(path, encoding="utf-8", errors="replace") as f:
                text = code(f.read())
            tapped = tapped or ".notificationOpens(" in text
            where = os.path.relpath(path, root)
            if re.search(r"Tests?/", where):
                continue
            marked.update(MARKED.findall(text))
            sources.append((where, text))
    for where, text in sources:
        def line(m):
            return f"{where}:{text.count(chr(10), 0, m.start()) + 1}"
        delegates += [line(m) for m in re.finditer(r"\bUNUserNotificationCenterDelegate\b", text)][:1]
        waits += [(m.group(1).split()[0], line(m)) for m in ASYNC.finditer(text) if not on_main(text, m.start(), marked)]
    lines = []
    if delegates and not tapped:
        lines.append(f"**No test taps a notification.** The app handles them ({delegates[0]}), and a tap that closes the app would pass every "
                     "check. Add `feel.notificationOpens(in:payload:landing:leave:)` to a Feel test that runs on iOS 27.2 or later.")
        print("::warning title=No test taps a notification::This app handles notifications and no Feel test taps one. "
              "Call feel.notificationOpens(in:payload:landing:leave:).", file=sys.stderr)
    if waits:
        lines += ["**iOS 27 can close the app when a notification is tapped or arrives.** These methods are `async` and not marked "
                  "`@MainActor`, so they may answer UIKit off the main thread. Use the `withCompletionHandler` form, and call the handler on the main thread:",
                  "\n".join(f"- `{name}` ({at})" for name, at in waits)]
        print(f"::warning title=A notification can close this app on iOS 27::{waits[0][1]} is async and not marked @MainActor. Use the withCompletionHandler form.", file=sys.stderr)
    return "\n\n".join(lines) + "\n" if lines else ""


def selftest():
    broken = ("extension Alerts: UNUserNotificationCenterDelegate {\n  func userNotificationCenter(_ c: UNUserNotificationCenter,\n"
              "    willPresent notification: UNNotification\n  ) async -> UNNotificationPresentationOptions { [] }\n"
              "  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {}\n}\n")
    fixed = ("class D: NSObject, UNUserNotificationCenterDelegate {\n  // didReceive response: UNNotificationResponse) async\n"
             "  func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive response: UNNotificationResponse,\n"
             "    withCompletionHandler h: @escaping () -> Void) { h() }\n}\n")
    marked = broken.replace("  func", "  @MainActor\n  func")
    call = "feel.expect(feel.notificationOpens(in: \"a.b\", landing: x))\n"

    def told(files):
        with tempfile.TemporaryDirectory() as root, contextlib.redirect_stderr(io.StringIO()) as warned:
            for name, text in files.items():
                os.makedirs(os.path.dirname(os.path.join(root, name)), exist_ok=True)
                with open(os.path.join(root, name), "w") as f:
                    f.write(text)
            return report(root), warned.getvalue().count("::warning")
    said, warnings = told({"App/A.swift": broken})
    assert "runs on iOS 27.2 or later" in said, said
    assert "No test taps a notification" in said and "- `willPresent` (App/A.swift:3)\n- `didReceive` (App/A.swift:5)" in said and warnings == 2, said
    said, warnings = told({"App/A.swift": fixed})
    assert "No test taps" in said and "async" not in said and warnings == 1, said
    assert told({"App/A.swift": marked, "AppUITests/T.swift": call}) == ("", 0)
    assert told({"App/A.swift": marked.replace("  @MainActor\n", "", 1), "AppUITests/T.swift": call})[1] == 1, "one of the two is marked"
    above = broken.replace("  func", "  @MainActor var model: Model?\n  nonisolated func")
    assert told({"App/A.swift": above, "AppUITests/T.swift": call})[1] == 1, "the property is marked, not the method"
    assert told({"App/A.swift": broken.replace("  func", "  @MainActor @objc(a:b:) public func"), "AppUITests/T.swift": call}) == ("", 0)
    whole = "@MainActor\n" + broken
    assert told({"App/A.swift": whole, "AppUITests/T.swift": call}) == ("", 0), "the extension is marked"
    owner = {"App/B.swift": "@MainActor\nfinal class Alerts: NSObject { var shown = [1].map { $0 } }\n", "AppUITests/T.swift": call}
    assert told({"App/A.swift": broken, **owner}) == ("", 0), "an extension of a marked class"
    assert told({"App/A.swift": broken.replace("  func", "  nonisolated func"), **owner})[1] == 1, "nonisolated takes a method off it"
    assert told({"App/A.swift": "@MainActor final class Other { func go() { run { } } }\n" + broken, "AppUITests/T.swift": call})[1] == 1, "another type is marked"
    assert told({"App/A.swift": fixed, "AppUITests/T.swift": call}) == ("", 0)
    said, warnings = told({"App/A.swift": fixed, "AppUITests/T.swift": "// " + call})
    assert warnings == 1, "a call in a comment is no call"
    assert told({"App/A.swift": "struct Row: View {}\n", "AppTests/T.swift": broken}) == ("", 0)
    print("feel-notifications selftest: ok")


if __name__ == "__main__":
    if sys.argv[1:] == ["--selftest"]:
        selftest()
    elif len(sys.argv) == 2:
        print(report(sys.argv[1]), end="")
    else:
        sys.exit(__doc__)
