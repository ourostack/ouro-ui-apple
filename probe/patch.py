"""patch.py <arm>: adds the hold to Poopalz and makes its Settings page read a value of the environment itself. kit pushes it in
OuroPushedPage, boxed in a VStack and direct bare; kept and scaled push it bare, reading through @OuroKeptState or @ScaledMetric."""
import pathlib, sys
arm = sys.argv[1]; app = pathlib.Path(arm) / "app"
def once(s, old, new):
    assert s.count(old) == 1, (old, s.count(old))
    return s.replace(old, new)
p = app / "project.yml"
p.write_text(once(p.read_text(), "    url: https://github.com/ourostack/ouro-ui-apple\n    exactVersion: 1.24.0\n",
                  "    url: https://github.com/ourostack/ouro-ui-apple\n    branch: slugger-mini/safe-push\n"))
p = app / "Poopalz/App/PoopalzApp.swift"
p.write_text(once(p.read_text(), "    let model = AppModel.live()\n", "    let model = { Hold.start(); return AppModel.live() }()\n"))
p = app / "Poopalz/Features/Me/SettingsView.swift"; s = p.read_text()
at = s.index("struct SettingsView: View"); body = "    var body: some View {\n"; end = s.index(body, at)
read = {"kept": "@OuroKeptState private var read = 0", "scaled": "@ScaledMetric private var read: CGFloat = 10"}.get(arm, "@Environment(\\.dismiss) private var read")
binding = "    @Binding var asking: SettingsQuestion?\n"
head = once(s[at:end], binding, "    " + read + "\n" + binding)
s = s[:at] + head + body + "        let _ = Hold.bodies += 1\n        let _ = Self._printChanges()\n" + s[end + len(body):]
p.write_text(s)
p = app / "Poopalz/Features/Me/MeView.swift"; s = p.read_text()
page = "SettingsView(asking: $asking)"
pushed = {"kit": "OuroPushedPage { " + page + " }", "boxed": "VStack(spacing: 0) { " + page + " }"}.get(arm, page)
s = once(s, "{ " + page + " }", "{ let _ = Hold.asks += 1; " + pushed + " }")
nav = "            .navigationDestination(isPresented: model.sheet($inSettings))"
s = once(s, nav, "            .onAppear { Hold.open { inSettings = model.visit } }\n" + nav)
p.write_text(s)
