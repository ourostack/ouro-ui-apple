exec(open("probe.py").read().split("rt=[r for r")[0])
rt=[r for r in json.loads(sc("list","runtimes","-j").stdout)["runtimes"] if r["platform"]=="iOS" and r["isAvailable"]][-1]
ty=[d for d in rt["supportedDeviceTypes"] if "iPhone 17" in d["name"]][0]
mk=lambda n: sc("create",n,ty["identifier"],rt["identifier"]).stdout.strip()
A=mk("A");sc("boot",A);sc("bootstatus",A)
M="com.example.marker413"
print(sh("bash","-c","ps -axo pid,command | grep '[l]aunchd_sim'").stdout)
exe=sh("bash","-c","for p in $(pgrep launchd_sim); do lsof -p $p | awk '{print $4,$5,$NF}'; done").stdout;print(exe[:6000])
b=sh("bash","-c","ls /Library/Developer/CoreSimulator/Volumes/*/Library/Developer/CoreSimulator/Profiles/Runtimes/*.simruntime/Contents/Resources/RuntimeRoot/sbin/launchd_sim").stdout.splitlines()
if b: print(sh("bash","-c",f"strings -a '{b[0]}' | grep -iE 'disabled|overrid|xpc.launchd|var/|\\.plist|SIMULATOR|/tmp|%s/' | head -80").stdout)
print("BIN",b)
time.sleep(60);sh("touch","/tmp/before413");time.sleep(2)
r=sc("spawn",A,"launchctl","disable","system/"+M);print(r)
time.sleep(5)
def look(tag):
    f=sh("bash","-c",f"sudo find /private/var /Users/runner/Library /Library/Developer/CoreSimulator -path '*/Volumes/*' -prune -o -type f -newer /tmp/before413 -size -4096k -print0 2>/dev/null | sudo xargs -0 grep -la {M} 2>/dev/null",t=400);print(tag,"rc",f.returncode,"\n"+f.stdout)
    for p in f.stdout.splitlines():
        if ".log" not in p and "tracev3" not in p: print(p,sh("bash","-c",f"sudo ls -l '{p}'; sudo plutil -p '{p}' | head -50").stdout)
    print(sh("bash","-c",f"sudo ls -lRa /private/var/tmp/com.apple.CoreSimulator.SimDevice.{A}").stdout[:3000])
look("while up")
sc("shutdown",A);time.sleep(5)
look("after shutdown")
