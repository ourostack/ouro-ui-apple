exec(open("probe.py").read().split("rt=[r for r")[0])
rt=[r for r in json.loads(sc("list","runtimes","-j").stdout)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]][-1]
ty=[d for d in rt["supportedDeviceTypes"] if "iPhone 17" in d["name"]][0]
mk=lambda n: sc("create",n,ty["identifier"],rt["identifier"]).stdout.strip()
A=mk("A");sc("boot",A);sc("bootstatus",A)
M="com.example.marker413"
print(sh("bash","-c","ps -axo pid,command | grep '[l]aunchd_sim'").stdout)
exe=sh("bash","-c","for p in $(pgrep launchd_sim); do lsof -p $p | awk '{print $4,$5,$NF}'; done").stdout;print(exe[:6000])
b=[l.split()[-1] for l in exe.splitlines() if l.endswith("launchd_sim")]
if b: print(sh("bash","-c",f"strings -a '{b[0]}' | grep -iE 'disabled|overrid|xpc.launchd|var/|\\.plist|SIMULATOR|/tmp|%s/' | head -80").stdout)
print("BIN",b)
time.sleep(60);t0=time.time();time.sleep(2)
r=sc("spawn",A,"launchctl","disable","system/"+M);print(r)
time.sleep(5)
look="for d in /private/var /Users/runner/Library /Library/Developer /private/tmp; do sudo grep -rlsa --exclude='*.log' --exclude='*.tracev3' --exclude-dir=Volumes "+M+" $d 2>/dev/null; done"
print("FILES while up:\n"+sh("bash","-c",look,t=900).stdout)
sc("shutdown",A);time.sleep(5)
f=sh("bash","-c",look,t=900).stdout;print("FILES after shutdown:\n"+f)
for p in f.split("\n"):
    if p.endswith("plist"): print(p,sh("bash","-c",f"sudo ls -l '{p}'; sudo plutil -p '{p}' | head -50").stdout)
