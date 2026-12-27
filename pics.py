import json, pathlib, subprocess, sys
src, out = map(pathlib.Path, sys.argv[1:])
for t in json.load(open(src / "manifest.json")):
    for a in t["attachments"]:
        n = a.get("suggestedHumanReadableName", "")
        if n.startswith("SEE-"):
            f = out / (n.split("_")[0] + ".jpg")
            subprocess.run(["sips", "-s", "format", "jpeg", "-Z", "1100", str(src / a["exportedFileName"]), "--out", str(f)], stdout=subprocess.DEVNULL)
