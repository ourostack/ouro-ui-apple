"""patch.py <arm>: adds the hold to Poopalz's own v1.24.0 update commit. shipped keeps its Settings as it is; the others
make the page read ouroToast itself: outer pushes it through a small view that reads nothing, direct pushes it bare."""
import pathlib, sys
arm = sys.argv[1]; app = pathlib.Path(arm) / "app"
assert "    url: https://github.com/ourostack/ouro-ui-apple\n    exactVersion: 1.24.0\n" in (app / "project.yml").read_text()
def once(s, old, new):
    assert s.count(old) == 1, (old, s.count(old))
    return s.replace(old, new)
p = app / "Poopalz/App/PoopalzApp.swift"
p.write_text(once(p.read_text(), "    let model = AppModel.live()\n", "    let model = { Hold.start(); return AppModel.live() }()\n"))
p = app / "Poopalz/Features/Me/SettingsView.swift"; s = p.read_text()
at = s.index("struct SettingsView: View"); body = "    var body: some View {\n"; end = s.index(body, at)
head = s[at:end]; assert "ouroToast" not in head
if arm != "shipped":
    head = once(head, "    @Binding var asking: SettingsQuestion?\n", "    @Environment(\\.ouroToast) private var read\n    @Binding var asking: SettingsQuestion?\n")
s = s[:at] + head + body + "        let _ = Hold.bodies += 1\n        let _ = Self._printChanges()\n" + s[end + len(body):]
if arm == "outer":
    s += "\nstruct SettingsOuter: View { @Binding var asking: SettingsQuestion?; var body: some View { SettingsView(asking: $asking) } }\n"
p.write_text(s)
p = app / "Poopalz/Features/Me/MeView.swift"; s = p.read_text()
page = "SettingsOuter" if arm == "outer" else "SettingsView"
s = once(s, "{ SettingsView(asking: $asking) }", "{ let _ = Hold.asks += 1; " + page + "(asking: $asking) }")
nav = "            .navigationDestination(isPresented: model.sheet($inSettings))"
s = once(s, nav, "            .onAppear { Hold.open { inSettings = model.visit } }\n" + nav)
p.write_text(s)
